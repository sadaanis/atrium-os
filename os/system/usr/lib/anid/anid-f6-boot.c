/*
 * anid-f6-boot.c — Early initramfs + boot-time F6 key monitor & Limine visibility toggle.
 *
 * Normal boots run silent (`timeout: 0`, `quiet: yes`, `terse: yes`).
 * Spamming F6 during kernel/initramfs/Bootintro updates limine.conf to show the
 * boot menu (`timeout: 15`, `quiet: no`, `terse: no`) with a one-shot marker,
 * syncs storage, and reboots immediately. On that next boot, `--silence` detects
 * the marker and restores silent mode for future boots.
 */

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef KEY_F6
#define KEY_F6 64
#endif

#define MAX_EVDEVS 64
#define BITS_PER_LONG (sizeof(unsigned long) * 8)
#define NBITS(x) ((((x) - 1) / BITS_PER_LONG) + 1)
#define TEST_BIT(bit, arr) (((arr)[(bit) / BITS_PER_LONG] >> ((bit) % BITS_PER_LONG)) & 1UL)

static volatile sig_atomic_t g_stop = 0;
static const char *g_pidfile = NULL;

static void handle_sig(int sig) {
    (void)sig;
    g_stop = 1;
}

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000LL + (ts.tv_nsec / 1000000LL);
}

static void remove_pidfile(void) {
    if (g_pidfile && *g_pidfile) {
        unlink(g_pidfile);
    }
}

static bool write_pidfile(const char *path) {
    if (!path || !*path) return true;
    FILE *fp = fopen(path, "w");
    if (!fp) return false;
    fprintf(fp, "%d\n", (int)getpid());
    fclose(fp);
    g_pidfile = path;
    atexit(remove_pidfile);
    return true;
}

static int run_cmd(char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2) close(devnull);
        }
        execvp(argv[0], argv);
        _exit(127);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0) return -1;
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static bool is_global_key(const char *line, const char *key) {
    while (*line == ' ' || *line == '\t') line++;
    size_t klen = strlen(key);
    if (strncmp(line, key, klen) != 0) return false;
    const char *p = line + klen;
    while (*p == ' ' || *p == '\t') p++;
    return (*p == ':');
}

static bool is_entry_header(const char *line) {
    while (*line == ' ' || *line == '\t') line++;
    return (*line == '/');
}

static void oneshot_path_for(const char *conf_path, char *out, size_t out_sz) {
    const char *slash = strrchr(conf_path, '/');
    if (slash) {
        size_t dlen = (size_t)(slash - conf_path);
        snprintf(out, out_sz, "%.*s/.anid-limine-oneshot", (int)dlen, conf_path);
    } else {
        snprintf(out, out_sz, ".anid-limine-oneshot");
    }
}

static void fsync_parent_dir(const char *path) {
    const char *slash = strrchr(path, '/');
    if (!slash) return;
    size_t dlen = (size_t)(slash - path);
    char dirbuf[PATH_MAX];
    if (dlen == 0) {
        strcpy(dirbuf, "/");
    } else if (dlen < sizeof(dirbuf)) {
        memcpy(dirbuf, path, dlen);
        dirbuf[dlen] = '\0';
    } else {
        return;
    }
    int dfd = open(dirbuf, O_RDONLY | O_DIRECTORY);
    if (dfd >= 0) {
        fsync(dfd);
        close(dfd);
    }
}

static bool rewrite_limine_conf(const char *conf_path, bool reveal, bool force_silence) {
    struct stat st;
    if (stat(conf_path, &st) != 0 || !S_ISREG(st.st_mode)) {
        return false;
    }

    char marker_path[PATH_MAX];
    oneshot_path_for(conf_path, marker_path, sizeof(marker_path));
    bool has_marker = (access(marker_path, F_OK) == 0);

    if (!reveal && !has_marker && !force_silence) {
        return true; /* Normal silent boot: nothing to reset. */
    }

    FILE *in = fopen(conf_path, "r");
    if (!in) return false;

    char tmp_path[PATH_MAX];
    snprintf(tmp_path, sizeof(tmp_path), "%s.tmp", conf_path);
    FILE *out = fopen(tmp_path, "w");
    if (!out) {
        fclose(in);
        return false;
    }

    if (reveal) {
        fprintf(out, "timeout: 15\nquiet: no\nterse: no\n");
    } else {
        fprintf(out, "timeout: 0\nquiet: yes\nterse: yes\n");
    }

    char line[4096];
    bool in_entries = false;
    while (fgets(line, sizeof(line), in)) {
        if (!in_entries) {
            if (is_entry_header(line)) {
                in_entries = true;
            } else if (is_global_key(line, "timeout") ||
                       is_global_key(line, "quiet") ||
                       is_global_key(line, "terse")) {
                continue;
            }
        }
        fputs(line, out);
    }

    fclose(in);
    fflush(out);
    fsync(fileno(out));
    fclose(out);

    if (rename(tmp_path, conf_path) != 0) {
        unlink(tmp_path);
        return false;
    }

    if (reveal) {
        int mfd = open(marker_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (mfd >= 0) {
            const char *msg = "1\n";
            (void)write(mfd, msg, 2);
            fsync(mfd);
            close(mfd);
        }
    } else if (has_marker) {
        unlink(marker_path);
    }

    fsync_parent_dir(conf_path);
    sync();
    return true;
}

static const char *const MOUNTED_CANDIDATES[] = {
    "/boot/limine.conf",
    "/boot/limine/limine.conf",
    "/boot/EFI/limine/limine.conf",
    "/boot/EFI/BOOT/limine.conf",
    "/efi/limine.conf",
    "/efi/EFI/limine/limine.conf",
    NULL,
};

static const char *const REL_CANDIDATES[] = {
    "limine.conf",
    "limine/limine.conf",
    "EFI/limine/limine.conf",
    "EFI/BOOT/limine.conf",
    "boot/limine.conf",
    "boot/limine/limine.conf",
    NULL,
};

static int update_mounted_confs(const char *root_prefix, bool reveal, bool force_silence) {
    int updated = 0;
    for (int i = 0; MOUNTED_CANDIDATES[i]; i++) {
        char full[PATH_MAX];
        if (root_prefix && *root_prefix) {
            snprintf(full, sizeof(full), "%s%s", root_prefix, MOUNTED_CANDIDATES[i]);
        } else {
            snprintf(full, sizeof(full), "%s", MOUNTED_CANDIDATES[i]);
        }
        if (access(full, F_OK) == 0 && rewrite_limine_conf(full, reveal, force_silence)) {
            updated++;
        }
    }
    return updated;
}

static int probe_and_update_partitions(bool reveal) {
    DIR *d = opendir("/sys/class/block");
    if (!d) return 0;

    mkdir("/run", 0755);
    mkdir("/run/anid-f6-mnt", 0755);

    int total_updated = 0;
    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] == '.') continue;
        char part_flag[PATH_MAX];
        snprintf(part_flag, sizeof(part_flag), "/sys/class/block/%s/partition", ent->d_name);
        if (access(part_flag, F_OK) != 0) continue;

        char dev[PATH_MAX];
        snprintf(dev, sizeof(dev), "/dev/%s", ent->d_name);
        if (access(dev, F_OK) != 0) continue;

        char *mount_ro_vfat[] = {"mount", "-t", "vfat", "-o", "ro", dev, "/run/anid-f6-mnt", NULL};
        char *mount_ro_any[] = {"mount", "-o", "ro", dev, "/run/anid-f6-mnt", NULL};
        if (run_cmd(mount_ro_vfat) != 0 && run_cmd(mount_ro_any) != 0) {
            continue;
        }

        bool found = false;
        for (int i = 0; REL_CANDIDATES[i]; i++) {
            char cand[PATH_MAX];
            snprintf(cand, sizeof(cand), "/run/anid-f6-mnt/%s", REL_CANDIDATES[i]);
            if (access(cand, F_OK) == 0) {
                found = true;
                break;
            }
        }

        if (found) {
            char *remount_rw[] = {"mount", "-o", "remount,rw", "/run/anid-f6-mnt", NULL};
            if (run_cmd(remount_rw) == 0) {
                for (int i = 0; REL_CANDIDATES[i]; i++) {
                    char cand[PATH_MAX];
                    snprintf(cand, sizeof(cand), "/run/anid-f6-mnt/%s", REL_CANDIDATES[i]);
                    if (access(cand, F_OK) == 0 && rewrite_limine_conf(cand, reveal, false)) {
                        total_updated++;
                    }
                }
            }
        }

        char *umount_argv[] = {"umount", "/run/anid-f6-mnt", NULL};
        run_cmd(umount_argv);
        if (total_updated > 0) break;
    }

    closedir(d);
    return total_updated;
}

static bool has_f6_key(int fd) {
    unsigned long evbit[NBITS(EV_MAX)] = {0};
    unsigned long keybit[NBITS(KEY_MAX)] = {0};
    if (ioctl(fd, EVIOCGBIT(0, sizeof(evbit)), evbit) < 0) return false;
    if (!TEST_BIT(EV_KEY, evbit)) return false;
    if (ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keybit)), keybit) < 0) return false;
    return TEST_BIT(KEY_F6, keybit) != 0;
}

typedef struct {
    int fd;
    dev_t rdev;
} EvDev;

static void refresh_evdevs(EvDev devs[MAX_EVDEVS], int *count) {
    DIR *d = opendir("/dev/input");
    if (!d) return;

    struct dirent *ent;
    while ((ent = readdir(d)) != NULL && *count < MAX_EVDEVS) {
        if (strncmp(ent->d_name, "event", 5) != 0) continue;
        char path[PATH_MAX];
        snprintf(path, sizeof(path), "/dev/input/%s", ent->d_name);
        struct stat st;
        if (stat(path, &st) != 0) continue;

        bool already = false;
        for (int i = 0; i < *count; i++) {
            if (devs[i].rdev == st.st_rdev) {
                already = true;
                break;
            }
        }
        if (already) continue;

        int fd = open(path, O_RDONLY | O_NONBLOCK);
        if (fd < 0) continue;
        if (!has_f6_key(fd)) {
            close(fd);
            continue;
        }
        devs[*count].fd = fd;
        devs[*count].rdev = st.st_rdev;
        (*count)++;
    }
    closedir(d);
}

static void trigger_reboot_sequence(void) {
    int tty = open("/dev/tty1", O_WRONLY);
    if (tty >= 0) {
        const char *msg = "\r\n[AnidOS] F6 detected — rebooting into Limine boot menu...\r\n";
        (void)write(tty, msg, strlen(msg));
        close(tty);
    }

    int count = update_mounted_confs("", true, false);
    if (count == 0) {
        count = probe_and_update_partitions(true);
    }
    sync();

    /* Only reboot if a real Limine installation was updated (no-op reboot loop prevention). */
    if (count == 0) {
        return;
    }

    if (access("/run/systemd/system", F_OK) == 0) {
        char *kill_mpv[] = {"pkill", "-9", "-x", "mpv", NULL};
        (void)run_cmd(kill_mpv);
        char *rb[] = {"systemctl", "--no-block", "reboot", "--force", NULL};
        (void)run_cmd(rb);
        usleep(1500000);
    }
    sync();
    reboot(RB_AUTOBOOT);
}

static int run_daemon(int max_secs) {
    EvDev devs[MAX_EVDEVS];
    int count = 0;
    int64_t press_times[8] = {0};
    int press_idx = 0;
    int64_t repeat_times[8] = {0};
    int repeat_idx = 0;
    int64_t start_ms = now_ms();

    signal(SIGTERM, handle_sig);
    signal(SIGINT, handle_sig);

    while (!g_stop) {
        if (max_secs > 0 && (now_ms() - start_ms) >= (int64_t)max_secs * 1000LL) {
            break;
        }
        refresh_evdevs(devs, &count);

        if (count <= 0) {
            usleep(100000);
            continue;
        }
        int bounded = count > MAX_EVDEVS ? MAX_EVDEVS : count;

        struct pollfd pfds[MAX_EVDEVS];
        for (int i = 0; i < bounded; i++) {
            pfds[i].fd = devs[i].fd;
            pfds[i].events = POLLIN;
            pfds[i].revents = 0;
        }

        int rc = poll(pfds, (nfds_t)bounded, 200);
        if (rc <= 0) continue;

        for (int i = bounded - 1; i >= 0; i--) {
            if (pfds[i].revents & (POLLERR | POLLHUP | POLLNVAL)) {
                close(devs[i].fd);
                devs[i] = devs[count - 1];
                count--;
                continue;
            }
            if (!(pfds[i].revents & POLLIN)) continue;

            struct input_event ev;
            while (read(devs[i].fd, &ev, sizeof(ev)) == (ssize_t)sizeof(ev)) {
                if (ev.type == EV_KEY && ev.code == KEY_F6) {
                    int64_t t = now_ms();
                    if (ev.value == 1) {
                        press_times[press_idx % 8] = t;
                        press_idx++;
                        int recent = 0;
                        int limit = press_idx < 8 ? press_idx : 8;
                        for (int j = 0; j < limit; j++) {
                            if (t - press_times[j] <= 2500) recent++;
                        }
                        if (recent >= 2) {
                            trigger_reboot_sequence();
                        }
                    } else if (ev.value == 2) {
                        repeat_times[repeat_idx % 8] = t;
                        repeat_idx++;
                        int recent = 0;
                        int limit = repeat_idx < 8 ? repeat_idx : 8;
                        for (int j = 0; j < limit; j++) {
                            if (t - repeat_times[j] <= 2000) recent++;
                        }
                        if (recent >= 5) {
                            trigger_reboot_sequence();
                        }
                    }
                }
            }
        }
    }

    for (int i = 0; i < count; i++) close(devs[i].fd);
    return 0;
}

int main(int argc, char **argv) {
    bool mode_daemon = false;
    bool mode_reveal = false;
    bool mode_silence = false;
    bool force_silence = false;
    bool do_reboot = false;
    int max_secs = 0;
    const char *root_prefix = "";
    const char *pidfile = NULL;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--daemon") == 0) mode_daemon = true;
        else if (strcmp(argv[i], "--reveal") == 0) mode_reveal = true;
        else if (strcmp(argv[i], "--silence") == 0) mode_silence = true;
        else if (strcmp(argv[i], "--force") == 0) force_silence = true;
        else if (strcmp(argv[i], "--reboot") == 0) do_reboot = true;
        else if (strcmp(argv[i], "--max-secs") == 0 && i + 1 < argc) max_secs = atoi(argv[++i]);
        else if (strcmp(argv[i], "--root") == 0 && i + 1 < argc) root_prefix = argv[++i];
        else if (strcmp(argv[i], "--pidfile") == 0 && i + 1 < argc) pidfile = argv[++i];
    }

    if (mode_silence) {
        update_mounted_confs(root_prefix, false, force_silence);
        return 0;
    }

    if (mode_reveal) {
        if (do_reboot && (!root_prefix || !*root_prefix)) {
            trigger_reboot_sequence();
        } else {
            int n = update_mounted_confs(root_prefix, true, false);
            if (n == 0 && (!root_prefix || !*root_prefix)) {
                probe_and_update_partitions(true);
            }
        }
        return 0;
    }

    if (mode_daemon) {
        write_pidfile(pidfile);
        return run_daemon(max_secs);
    }

    fprintf(stderr, "Usage: anid-f6-boot [--daemon [--pidfile PATH] [--max-secs N] | --reveal [--reboot] [--root DIR] | --silence [--force] [--root DIR]]\n");
    return 2;
}
