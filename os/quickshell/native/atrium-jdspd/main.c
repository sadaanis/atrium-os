/*
 * atrium-jdspd — Headless Zero-Qt PipeWire Daemon for libjamesdsp
 *
 * Exposes virtual sink `atrium_dsp_sink` ("Atrium Audio Engine (JamesDSP)")
 * and routes processed planar F32 stereo directly to the default output
 * sink via PipeWire (same node.link-group so hardware Speaker stays clock
 * driver with zero follower drift and ~4-6 MB RSS).
 *
 * Control socket: $XDG_RUNTIME_DIR/atrium-jdspd.sock
 * Commands:
 *   reload           - re-read ~/.config/jamesdsp/audio.conf live
 *   bypass 0|1       - instant click-free bypass toggle
 *   status           - JSON status snapshot
 *   quit             - clean shutdown
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/time.h>
#include <locale.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#if defined(__x86_64__) || defined(__i386__)
#include <xmmintrin.h>
#endif

#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>
#include <spa/param/props.h>

#include "JdspImpResToolbox.h"
#include "PrintfStdOutExtension.h"
#include "EELStdOutExtension.h"
#include "jdsp_header.h"

#define RING_CAP 65536u /* power of 2, ~1.36s @ 48 kHz */
#define RING_MASK (RING_CAP - 1u)
#define MAX_BLOCK 4096u

typedef struct {
    struct pw_main_loop *loop;
    struct pw_stream *in_stream;   /* Audio/Sink: atrium_dsp_sink */
    struct pw_stream *out_stream;  /* Stream/Output/Audio -> default sink */
    struct spa_source *sock_src;
    int listen_fd;
    char sock_path[256];
    char conf_path[512];

    JamesDSPLib *dsp;
    volatile int bypass;
    volatile int quitting;
    uint32_t sample_rate;
    uint32_t alloc_block;

    /* Lock-free SPSC ring buffer between in_stream and out_stream */
    float ring_l[RING_CAP];
    float ring_r[RING_CAP];
    volatile uint32_t r_head; /* written by in_stream */
    volatile uint32_t r_tail; /* read by out_stream */

    float tmp_in_l[MAX_BLOCK];
    float tmp_in_r[MAX_BLOCK];
    float tmp_out_l[MAX_BLOCK];
    float tmp_out_r[MAX_BLOCK];

    /* Cached IR/DDC/Liveprog state so unchanged reloads are instant */
    char last_convolver_file[512];
    int last_convolver_opt;
    char last_convolver_edit[128];
    char last_ddc_file[512];
    char last_liveprog_file[512];
    char last_eq_str[512];
} AtriumJdspd;

static AtriumJdspd *g_app = NULL;

static void jdsp_printf_noop(const char *msg, void *userdata) {
    (void)userdata;
    if (msg && msg[0] && getenv("ATRIUM_JDSP_DEBUG")) {
        fprintf(stderr, "[libjamesdsp] %s\n", msg);
    }
}

static char *trim_ws(char *s) {
    while (*s == ' ' || *s == '\t' || *s == '\r' || *s == '\n') s++;
    size_t n = strlen(s);
    while (n > 0 && (s[n - 1] == ' ' || s[n - 1] == '\t' || s[n - 1] == '\r' || s[n - 1] == '\n')) {
        s[--n] = '\0';
    }
    return s;
}

static char *strip_quotes(char *s) {
    s = trim_ws(s);
    size_t n = strlen(s);
    if (n >= 2 && s[0] == '"' && s[n - 1] == '"') {
        s[n - 1] = '\0';
        return s + 1;
    }
    return s;
}

static bool parse_bool(const char *v, bool def) {
    if (!v || !v[0]) return def;
    if (!strcasecmp(v, "true") || !strcmp(v, "1") || !strcasecmp(v, "yes")) return true;
    if (!strcasecmp(v, "false") || !strcmp(v, "0") || !strcasecmp(v, "no")) return false;
    return def;
}

static int parse_doubles(const char *s, double *out, int max_n) {
    if (!s || !s[0]) return 0;
    char buf[1024];
    snprintf(buf, sizeof(buf), "%s", s);
    int count = 0;
    char *save = NULL;
    char *tok = strtok_r(buf, ";", &save);
    while (tok && count < max_n) {
        out[count++] = strtod(trim_ws(tok), NULL);
        tok = strtok_r(NULL, ";", &save);
    }
    return count;
}

static int parse_ints(const char *s, int *out, int max_n) {
    if (!s || !s[0]) return 0;
    char buf[256];
    snprintf(buf, sizeof(buf), "%s", s);
    int count = 0;
    char *save = NULL;
    char *tok = strtok_r(buf, ";", &save);
    while (tok && count < max_n) {
        out[count++] = (int)strtol(trim_ws(tok), NULL, 10);
        tok = strtok_r(NULL, ";", &save);
    }
    return count;
}

static char *read_whole_file(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    if (sz <= 0 || sz > 8 * 1024 * 1024) {
        fclose(f);
        return NULL;
    }
    fseek(f, 0, SEEK_SET);
    char *buf = (char *)malloc((size_t)sz + 1);
    if (!buf) {
        fclose(f);
        return NULL;
    }
    size_t got = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[got] = '\0';
    return buf;
}

static void apply_audio_conf(AtriumJdspd *app) {
    if (!app->dsp) return;

    /* Defaults match JamesDSP clean neutral studio baseline */
    bool master_enable = false;
    double master_postgain = 0.0;
    double lim_threshold = -0.1;
    double lim_release = 60.0;

    bool tone_enable = false;
    int tone_filtertype = 0;
    int tone_interpolation = 0;
    char tone_eq[512] = "25;40;63;100;160;250;400;630;1000;1600;2500;4000;6300;10000;16000;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0";

    bool bass_enable = false;
    double bass_maxgain = 0.0;

    bool tube_enable = false;
    double tube_pregain = 260.0;

    bool compander_enable = false;
    int compander_granularity = 2;
    double compander_timeconstant = 0.22;
    int compander_tf = 0;
    char compander_response[512] = "95;200;400;800;1600;3400;7500;0;0;0;0;0;0;0";

    bool stereowide_enable = false;
    double stereowide_level = 60.0;

    bool crossfeed_enable = false;
    int crossfeed_mode = 0;

    bool reverb_enable = false;
    double rv_bassboost = 0.15, rv_decay = 3.2, rv_delay = 20.0;
    double rv_finaldry = -7.0, rv_finalwet = -9.0;
    double rv_lfo_spin = 0.7, rv_lfo_wander = 0.25;
    int rv_lpf_bass = 500, rv_lpf_damp = 7000, rv_lpf_input = 17000, rv_lpf_output = 10000, rv_osf = 1;
    double rv_refl_amt = 0.40, rv_refl_fac = 1.6, rv_refl_wid = 0.7;
    double rv_wet = -12.0, rv_width = 1.0;

    bool convolver_enable = false;
    char convolver_file[512] = "";
    int convolver_opt = 0;
    char convolver_edit[128] = "-80;-100;0;0;0;0";

    bool ddc_enable = false;
    char ddc_file[512] = "";

    bool liveprog_enable = false;
    char liveprog_file[512] = "";

    bool graphiceq_enable = false;
    char graphiceq_param[2048] = "";

    FILE *f = fopen(app->conf_path, "r");
    if (f) {
        char line[4096];
        while (fgets(line, sizeof(line), f)) {
            char *p = trim_ws(line);
            if (!p[0] || p[0] == '#') continue;
            char *eq = strchr(p, '=');
            if (!eq) continue;
            *eq = '\0';
            char *k = trim_ws(p);
            char *v = strip_quotes(eq + 1);

            if (!strcmp(k, "master_enable")) master_enable = parse_bool(v, false);
            else if (!strcmp(k, "master_postgain") || !strcmp(k, "postgain")) master_postgain = strtod(v, NULL);
            else if (!strcmp(k, "master_limthreshold") || !strcmp(k, "lim_threshold")) lim_threshold = strtod(v, NULL);
            else if (!strcmp(k, "master_limrelease") || !strcmp(k, "lim_release")) lim_release = strtod(v, NULL);
            else if (!strcmp(k, "tone_enable")) tone_enable = parse_bool(v, false);
            else if (!strcmp(k, "tone_filtertype")) tone_filtertype = atoi(v);
            else if (!strcmp(k, "tone_interpolation")) tone_interpolation = atoi(v);
            else if (!strcmp(k, "tone_eq")) snprintf(tone_eq, sizeof(tone_eq), "%s", v);
            else if (!strcmp(k, "bass_enable")) bass_enable = parse_bool(v, false);
            else if (!strcmp(k, "bass_maxgain")) bass_maxgain = strtod(v, NULL);
            else if (!strcmp(k, "tube_enable")) tube_enable = parse_bool(v, false);
            else if (!strcmp(k, "tube_pregain")) tube_pregain = strtod(v, NULL);
            else if (!strcmp(k, "compander_enable")) compander_enable = parse_bool(v, false);
            else if (!strcmp(k, "compander_granularity")) compander_granularity = atoi(v);
            else if (!strcmp(k, "compander_timeconstant")) compander_timeconstant = strtod(v, NULL);
            else if (!strcmp(k, "compander_time_freq_transforms") || !strcmp(k, "compander_tftransforms")) compander_tf = atoi(v);
            else if (!strcmp(k, "compander_response")) snprintf(compander_response, sizeof(compander_response), "%s", v);
            else if (!strcmp(k, "stereowide_enable")) stereowide_enable = parse_bool(v, false);
            else if (!strcmp(k, "stereowide_level")) stereowide_level = strtod(v, NULL);
            else if (!strcmp(k, "crossfeed_enable")) crossfeed_enable = parse_bool(v, false);
            else if (!strcmp(k, "crossfeed_mode")) crossfeed_mode = atoi(v);
            else if (!strcmp(k, "reverb_enable")) reverb_enable = parse_bool(v, false);
            else if (!strcmp(k, "reverb_bassboost")) rv_bassboost = strtod(v, NULL);
            else if (!strcmp(k, "reverb_decay")) rv_decay = strtod(v, NULL);
            else if (!strcmp(k, "reverb_delay")) rv_delay = strtod(v, NULL);
            else if (!strcmp(k, "reverb_finaldry")) rv_finaldry = strtod(v, NULL);
            else if (!strcmp(k, "reverb_finalwet")) rv_finalwet = strtod(v, NULL);
            else if (!strcmp(k, "reverb_lfo_spin")) rv_lfo_spin = strtod(v, NULL);
            else if (!strcmp(k, "reverb_lfo_wander")) rv_lfo_wander = strtod(v, NULL);
            else if (!strcmp(k, "reverb_lpf_bass")) rv_lpf_bass = atoi(v);
            else if (!strcmp(k, "reverb_lpf_damp")) rv_lpf_damp = atoi(v);
            else if (!strcmp(k, "reverb_lpf_input")) rv_lpf_input = atoi(v);
            else if (!strcmp(k, "reverb_lpf_output")) rv_lpf_output = atoi(v);
            else if (!strcmp(k, "reverb_osf")) rv_osf = atoi(v);
            else if (!strcmp(k, "reverb_reflection_amount")) rv_refl_amt = strtod(v, NULL);
            else if (!strcmp(k, "reverb_reflection_factor")) rv_refl_fac = strtod(v, NULL);
            else if (!strcmp(k, "reverb_reflection_width")) rv_refl_wid = strtod(v, NULL);
            else if (!strcmp(k, "reverb_wet")) rv_wet = strtod(v, NULL);
            else if (!strcmp(k, "reverb_width")) rv_width = strtod(v, NULL);
            else if (!strcmp(k, "convolver_enable")) convolver_enable = parse_bool(v, false);
            else if (!strcmp(k, "convolver_file")) snprintf(convolver_file, sizeof(convolver_file), "%s", v);
            else if (!strcmp(k, "convolver_optimization_mode")) convolver_opt = atoi(v);
            else if (!strcmp(k, "convolver_waveform_edit")) snprintf(convolver_edit, sizeof(convolver_edit), "%s", v);
            else if (!strcmp(k, "ddc_enable")) ddc_enable = parse_bool(v, false);
            else if (!strcmp(k, "ddc_file")) snprintf(ddc_file, sizeof(ddc_file), "%s", v);
            else if (!strcmp(k, "liveprog_enable")) liveprog_enable = parse_bool(v, false);
            else if (!strcmp(k, "liveprog_file")) snprintf(liveprog_file, sizeof(liveprog_file), "%s", v);
            else if (!strcmp(k, "graphiceq_enable")) graphiceq_enable = parse_bool(v, false);
            else if (!strcmp(k, "graphiceq_param")) snprintf(graphiceq_param, sizeof(graphiceq_param), "%s", v);
        }
        fclose(f);
    }

    if (lim_threshold > -0.09) lim_threshold = -0.09;
    if (lim_release < 0.15) lim_release = 0.15;

    app->bypass = master_enable ? 0 : 1;

    JamesDSPLib *d = app->dsp;
    jdsp_lock(d);

    JLimiterSetCoefficients(d, lim_threshold, lim_release);
    JamesDSPSetPostGain(d, master_postgain);

    /* 15-band Multimodal FIR/IIR Equalizer */
    if (tone_enable) {
        if (strcmp(app->last_eq_str, tone_eq) != 0) {
            double param[30];
            if (parse_doubles(tone_eq, param, 30) == 30) {
                MultimodalEqualizerAxisInterpolation(d, tone_interpolation, tone_filtertype, param, param + 15);
                snprintf(app->last_eq_str, sizeof(app->last_eq_str), "%s", tone_eq);
            }
        }
        MultimodalEqualizerEnable(d, 1);
    } else {
        MultimodalEqualizerDisable(d);
    }

    /* Graphic EQ */
    if (graphiceq_enable && graphiceq_param[0]) {
        ArbitraryResponseEqualizerStringParser(d, graphiceq_param);
        ArbitraryResponseEqualizerEnable(d, 1);
    } else {
        ArbitraryResponseEqualizerDisable(d);
    }

    /* Dynamic Bass Boost */
    if (bass_enable && bass_maxgain > 0.01) {
        BassBoostSetParam(d, (float)bass_maxgain);
        BassBoostEnable(d);
    } else {
        BassBoostDisable(d);
    }

    /* Vacuum Tube */
    if (tube_enable) {
        VacuumTubeSetGain(d, tube_pregain / 100.0);
        VacuumTubeEnable(d);
    } else {
        VacuumTubeDisable(d);
    }

    /* Dynamic Range Compander */
    if (compander_enable) {
        double cparam[14];
        if (compander_granularity < 2) compander_granularity = 2;
        if (compander_timeconstant < 0.22) compander_timeconstant = 0.22;
        if (parse_doubles(compander_response, cparam, 14) == 14) {
            CompressorSetParam(d, (float)compander_timeconstant, compander_granularity, compander_tf, 0);
            CompressorSetGain(d, cparam, cparam + 7, 1);
        }
        CompressorEnable(d, 1);
    } else {
        CompressorDisable(d);
    }

    /* Stereo Enhancement */
    if (stereowide_enable) {
        StereoEnhancementSetParam(d, (float)(stereowide_level / 100.0));
        StereoEnhancementEnable(d);
    } else {
        StereoEnhancementDisable(d);
    }

    /* Crossfeed (BS2B) */
    if (crossfeed_enable) {
        CrossfeedChangeMode(d, crossfeed_mode);
        CrossfeedEnable(d, 1);
    } else {
        CrossfeedDisable(d);
    }

    /* Reverb */
    if (reverb_enable) {
        sf_advancereverb(&d->reverb, (int)d->fs, rv_osf, (float)rv_refl_amt,
                         (float)rv_finalwet, (float)rv_finaldry,
                         (float)rv_refl_fac, (float)rv_refl_wid,
                         (float)rv_width, (float)rv_wet,
                         (float)rv_lfo_wander, (float)rv_bassboost,
                         (float)rv_lfo_spin, rv_lpf_input, rv_lpf_bass,
                         rv_lpf_damp, rv_lpf_output, (float)rv_decay,
                         (float)(rv_delay / 1000.0));
        ReverbEnable(d);
    } else {
        ReverbDisable(d);
    }

    /* Convolver */
    if (convolver_enable && convolver_file[0] && access(convolver_file, R_OK) == 0) {
        bool need_load = strcmp(app->last_convolver_file, convolver_file) != 0
                         || app->last_convolver_opt != convolver_opt
                         || strcmp(app->last_convolver_edit, convolver_edit) != 0;
        if (need_load) {
            int adv[6] = {-80, -100, 0, 0, 0, 0};
            parse_ints(convolver_edit, adv, 6);
            int imp_info[2] = {0, 0};
            float *ir = ReadImpulseResponseToFloat(convolver_file, (int)d->fs, imp_info, convolver_opt, adv);
            if (ir && imp_info[1] > 0 && imp_info[0] > 0) {
                Convolver1DDisable(d);
                Convolver1DLoadImpulseResponse(d, ir, (unsigned int)imp_info[0], (size_t)imp_info[1], 1);
                free(ir);
                snprintf(app->last_convolver_file, sizeof(app->last_convolver_file), "%s", convolver_file);
                app->last_convolver_opt = convolver_opt;
                snprintf(app->last_convolver_edit, sizeof(app->last_convolver_edit), "%s", convolver_edit);
                Convolver1DEnable(d);
            } else {
                free(ir);
                Convolver1DDisable(d);
            }
        } else {
            Convolver1DEnable(d);
        }
    } else {
        Convolver1DDisable(d);
    }

    /* ViperDDC */
    if (ddc_enable && ddc_file[0] && access(ddc_file, R_OK) == 0) {
        if (strcmp(app->last_ddc_file, ddc_file) != 0) {
            char *txt = read_whole_file(ddc_file);
            if (txt) {
                DDCStringParser(d, txt);
                free(txt);
                snprintf(app->last_ddc_file, sizeof(app->last_ddc_file), "%s", ddc_file);
            }
        }
        if (DDCEnable(d, 1) <= 0) DDCDisable(d);
    } else {
        DDCDisable(d);
    }

    /* Liveprog EEL2 */
    if (liveprog_enable && liveprog_file[0] && access(liveprog_file, R_OK) == 0) {
        if (strcmp(app->last_liveprog_file, liveprog_file) != 0) {
            char *txt = read_whole_file(liveprog_file);
            if (txt) {
                LiveProgStringParser(d, txt);
                free(txt);
                snprintf(app->last_liveprog_file, sizeof(app->last_liveprog_file), "%s", liveprog_file);
            }
        }
        LiveProgEnable(d);
    } else {
        LiveProgDisable(d);
    }

    jdsp_unlock(d);
}

static inline void flush_denormals(void) {
#if defined(__x86_64__) || defined(__i386__)
    static __thread int flushed = 0;
    if (!flushed) {
        _mm_setcsr(_mm_getcsr() | 0x8040u); /* FTZ | DAZ */
        flushed = 1;
    }
#endif
}

static void on_in_process(void *userdata) {
    AtriumJdspd *app = (AtriumJdspd *)userdata;
    flush_denormals();

    struct pw_buffer *b = pw_stream_dequeue_buffer(app->in_stream);
    if (!b) return;

    struct spa_buffer *buf = b->buffer;
    if (buf->n_datas < 2 || !buf->datas[0].data || !buf->datas[1].data) {
        pw_stream_queue_buffer(app->in_stream, b);
        return;
    }

    uint32_t n_frames = buf->datas[0].chunk->size / sizeof(float);
    const float *in_l = (const float *)buf->datas[0].data;
    const float *in_r = (const float *)buf->datas[1].data;

    uint32_t head = __atomic_load_n(&app->r_head, __ATOMIC_RELAXED);
    uint32_t tail = __atomic_load_n(&app->r_tail, __ATOMIC_ACQUIRE);
    uint32_t free_space = RING_CAP - (head - tail) - 1u;
    if (n_frames > free_space) {
        /* Keep latency tight on consumer stalls rather than accumulating lag */
        uint32_t drop = n_frames - free_space;
        __atomic_store_n(&app->r_tail, tail + drop, __ATOMIC_RELEASE);
    }

    for (uint32_t i = 0; i < n_frames; ++i) {
        app->ring_l[(head + i) & RING_MASK] = in_l[i];
        app->ring_r[(head + i) & RING_MASK] = in_r[i];
    }
    __atomic_store_n(&app->r_head, head + n_frames, __ATOMIC_RELEASE);

    pw_stream_queue_buffer(app->in_stream, b);
}

static void on_out_process(void *userdata) {
    AtriumJdspd *app = (AtriumJdspd *)userdata;
    flush_denormals();

    struct pw_buffer *b = pw_stream_dequeue_buffer(app->out_stream);
    if (!b) return;

    struct spa_buffer *buf = b->buffer;
    if (buf->n_datas < 2 || !buf->datas[0].data || !buf->datas[1].data) {
        pw_stream_queue_buffer(app->out_stream, b);
        return;
    }

    uint32_t stride = sizeof(float);
    uint32_t n_frames = buf->datas[0].maxsize / stride;
    if (b->requested && b->requested < n_frames) {
        n_frames = (uint32_t)b->requested;
    }
    if (n_frames > MAX_BLOCK) n_frames = MAX_BLOCK;

    float *out_l = (float *)buf->datas[0].data;
    float *out_r = (float *)buf->datas[1].data;

    uint32_t head = __atomic_load_n(&app->r_head, __ATOMIC_ACQUIRE);
    uint32_t tail = __atomic_load_n(&app->r_tail, __ATOMIC_RELAXED);
    uint32_t avail = head - tail;
    uint32_t take = avail < n_frames ? avail : n_frames;

    for (uint32_t i = 0; i < take; ++i) {
        app->tmp_in_l[i] = app->ring_l[(tail + i) & RING_MASK];
        app->tmp_in_r[i] = app->ring_r[(tail + i) & RING_MASK];
    }
    __atomic_store_n(&app->r_tail, tail + take, __ATOMIC_RELEASE);

    if (take < n_frames) {
        memset(app->tmp_in_l + take, 0, (n_frames - take) * sizeof(float));
        memset(app->tmp_in_r + take, 0, (n_frames - take) * sizeof(float));
    }

    if (app->bypass || !app->dsp) {
        memcpy(out_l, app->tmp_in_l, n_frames * sizeof(float));
        memcpy(out_r, app->tmp_in_r, n_frames * sizeof(float));
    } else if (pthread_mutex_trylock(&app->dsp->m_in_processing) == 0) {
        if (n_frames > app->alloc_block) {
            app->alloc_block = n_frames;
        }
        app->dsp->processFloatDeinterleaved(app->dsp,
                                            app->tmp_in_l, app->tmp_in_r,
                                            app->tmp_out_l, app->tmp_out_r,
                                            n_frames);
        pthread_mutex_unlock(&app->dsp->m_in_processing);
        memcpy(out_l, app->tmp_out_l, n_frames * sizeof(float));
        memcpy(out_r, app->tmp_out_r, n_frames * sizeof(float));
    } else {
        /* Config reload in progress on main thread — pass through cleanly, zero glitch */
        memcpy(out_l, app->tmp_in_l, n_frames * sizeof(float));
        memcpy(out_r, app->tmp_in_r, n_frames * sizeof(float));
    }

    buf->datas[0].chunk->offset = 0;
    buf->datas[0].chunk->stride = (int32_t)stride;
    buf->datas[0].chunk->size = n_frames * stride;
    buf->datas[1].chunk->offset = 0;
    buf->datas[1].chunk->stride = (int32_t)stride;
    buf->datas[1].chunk->size = n_frames * stride;

    pw_stream_queue_buffer(app->out_stream, b);
}

static void on_stream_param_changed(void *userdata, uint32_t id, const struct spa_pod *param) {
    AtriumJdspd *app = (AtriumJdspd *)userdata;
    if (!param || id != SPA_PARAM_Format) return;
    struct spa_audio_info info = {0};
    if (spa_format_parse(param, &info.media_type, &info.media_subtype) < 0) return;
    if (info.media_type != SPA_MEDIA_TYPE_audio || info.media_subtype != SPA_MEDIA_SUBTYPE_raw) return;
    if (spa_format_audio_raw_parse(param, &info.info.raw) < 0) return;
    if (info.info.raw.rate >= 8000 && info.info.raw.rate != app->sample_rate) {
        app->sample_rate = info.info.raw.rate;
        if (app->dsp) {
            jdsp_lock(app->dsp);
            JamesDSPSetSampleRate(app->dsp, (float)app->sample_rate, 0);
            jdsp_unlock(app->dsp);
        }
    }
}

static const struct pw_stream_events g_in_events = {
    PW_VERSION_STREAM_EVENTS,
    .param_changed = on_stream_param_changed,
    .process = on_in_process,
};

static const struct pw_stream_events g_out_events = {
    PW_VERSION_STREAM_EVENTS,
    .process = on_out_process,
};

static void *ctrl_thread_fn(void *userdata) {
    AtriumJdspd *app = (AtriumJdspd *)userdata;
    while (!app->quitting && app->listen_fd >= 0) {
        struct pollfd pfd = { .fd = app->listen_fd, .events = POLLIN };
        int pr = poll(&pfd, 1, 250);
        if (pr <= 0) continue;
        int cfd = accept(app->listen_fd, NULL, NULL);
        if (cfd < 0) continue;
        struct timeval tv = { .tv_sec = 1, .tv_usec = 0 };
        setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        char cmd[256] = {0};
        ssize_t n = read(cfd, cmd, sizeof(cmd) - 1);
        if (n > 0) {
            char *p = trim_ws(cmd);
            char reply[256] = "{\"ok\":true}\n";
            if (!strcmp(p, "reload")) {
                apply_audio_conf(app);
                snprintf(reply, sizeof(reply), "{\"ok\":true,\"bypass\":%s}\n", app->bypass ? "true" : "false");
            } else if (!strncmp(p, "bypass ", 7)) {
                app->bypass = (atoi(p + 7) != 0) ? 1 : 0;
                snprintf(reply, sizeof(reply), "{\"ok\":true,\"bypass\":%s}\n", app->bypass ? "true" : "false");
            } else if (!strcmp(p, "status")) {
                snprintf(reply, sizeof(reply),
                         "{\"ok\":true,\"engine\":\"libjamesdsp\",\"rate\":%u,\"bypass\":%s}\n",
                         app->sample_rate, app->bypass ? "true" : "false");
            } else if (!strcmp(p, "quit")) {
                app->quitting = 1;
                pw_main_loop_quit(app->loop);
            }
            (void)write(cfd, reply, strlen(reply));
        }
        close(cfd);
    }
    return NULL;
}

static void on_ctrl_socket(void *userdata, int fd, uint32_t mask) {
    (void)userdata; (void)fd; (void)mask;
}

static void on_signal_quit(void *userdata, int sig) {
    (void)sig;
    AtriumJdspd *app = (AtriumJdspd *)userdata;
    app->quitting = 1;
    pw_main_loop_quit(app->loop);
}

static void on_signal_reload(void *userdata, int sig) {
    (void)sig;
    AtriumJdspd *app = (AtriumJdspd *)userdata;
    apply_audio_conf(app);
}

int main(int argc, char *argv[]) {
    setlocale(LC_NUMERIC, "C");

    /* Optional client CLI helper: atrium-jdspd --ctl <cmd> */
    const char *rt = getenv("XDG_RUNTIME_DIR");
    if (!rt || !rt[0]) rt = "/tmp";
    char sock_path[256];
    snprintf(sock_path, sizeof(sock_path), "%s/atrium-jdspd.sock", rt);

    if (argc >= 3 && !strcmp(argv[1], "--ctl")) {
        int fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) return 1;
        struct sockaddr_un addr = {0};
        addr.sun_family = AF_UNIX;
        snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", sock_path);
        if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
            close(fd);
            return 1;
        }
        (void)write(fd, argv[2], strlen(argv[2]));
        (void)write(fd, "\n", 1);
        char buf[256];
        ssize_t n = read(fd, buf, sizeof(buf) - 1);
        if (n > 0) {
            buf[n] = '\0';
            fputs(buf, stdout);
        }
        close(fd);
        return 0;
    }

    pw_init(&argc, &argv);

    AtriumJdspd app;
    memset(&app, 0, sizeof(app));
    app.sample_rate = 48000;
    app.alloc_block = 1024;
    app.bypass = 1;
    app.listen_fd = -1;
    snprintf(app.sock_path, sizeof(app.sock_path), "%s", sock_path);

    const char *home = getenv("HOME");
    if (!home || !home[0]) home = "/tmp";
    snprintf(app.conf_path, sizeof(app.conf_path), "%s/.config/jamesdsp/audio.conf", home);
    g_app = &app;

    setPrintfStdOutHandler(jdsp_printf_noop, NULL);

    app.dsp = (JamesDSPLib *)calloc(1, sizeof(JamesDSPLib));
    if (!app.dsp) return 1;
    JamesDSPGlobalMemoryAllocation();
    JamesDSPInit(app.dsp, 1024, (float)app.sample_rate);
    apply_audio_conf(&app);

    app.loop = pw_main_loop_new(NULL);
    if (!app.loop) return 1;
    struct pw_loop *l = pw_main_loop_get_loop(app.loop);

    pw_loop_add_signal(l, SIGINT, on_signal_quit, &app);
    pw_loop_add_signal(l, SIGTERM, on_signal_quit, &app);
    pw_loop_add_signal(l, SIGHUP, on_signal_reload, &app);

    /* Control Unix socket handled on a dedicated non-blocking thread */
    pthread_t ctrl_tid = 0;
    bool ctrl_started = false;
    unlink(app.sock_path);
    app.listen_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (app.listen_fd >= 0) {
        struct sockaddr_un addr = {0};
        addr.sun_family = AF_UNIX;
        snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", app.sock_path);
        if (bind(app.listen_fd, (struct sockaddr *)&addr, sizeof(addr)) == 0
            && listen(app.listen_fd, 8) == 0) {
            if (pthread_create(&ctrl_tid, NULL, ctrl_thread_fn, &app) == 0) {
                ctrl_started = true;
            }
        } else {
            close(app.listen_fd);
            app.listen_fd = -1;
        }
    }

    uint8_t pod_buf[1024];
    struct spa_pod_builder pb = SPA_POD_BUILDER_INIT(pod_buf, sizeof(pod_buf));
    struct spa_audio_info_raw info = {
        .format = SPA_AUDIO_FORMAT_F32P,
        .rate = 48000,
        .channels = 2,
        .position = { SPA_AUDIO_CHANNEL_FL, SPA_AUDIO_CHANNEL_FR },
    };
    const struct spa_pod *params[1];
    params[0] = spa_format_audio_raw_build(&pb, SPA_PARAM_EnumFormat, &info);

    app.in_stream = pw_stream_new_simple(
        l,
        "atrium_dsp_sink",
        pw_properties_new(
            PW_KEY_MEDIA_TYPE, "Audio",
            PW_KEY_MEDIA_CATEGORY, "Playback",
            PW_KEY_MEDIA_CLASS, "Audio/Sink",
            PW_KEY_NODE_NAME, "atrium_dsp_sink",
            PW_KEY_NODE_DESCRIPTION, "Atrium Audio Engine (JamesDSP)",
            PW_KEY_NODE_VIRTUAL, "true",
            PW_KEY_NODE_GROUP, "atrium-jdspd",
            PW_KEY_NODE_LINK_GROUP, "atrium-jdspd",
            PW_KEY_NODE_PAUSE_ON_IDLE, "true",
            "priority.session", "1500",
            "node.dont-fallback", "false",
            "audio.channels", "2",
            "audio.position", "[ FL FR ]",
            NULL),
        &g_in_events,
        &app);

    app.out_stream = pw_stream_new_simple(
        l,
        "atrium_dsp_out",
        pw_properties_new(
            PW_KEY_MEDIA_TYPE, "Audio",
            PW_KEY_MEDIA_CATEGORY, "Playback",
            PW_KEY_MEDIA_ROLE, "DSP",
            PW_KEY_NODE_NAME, "atrium_dsp_out",
            PW_KEY_NODE_DESCRIPTION, "Atrium Audio Engine Output",
            PW_KEY_NODE_GROUP, "atrium-jdspd",
            PW_KEY_NODE_LINK_GROUP, "atrium-jdspd",
            PW_KEY_NODE_PASSIVE, "true",
            PW_KEY_NODE_PAUSE_ON_IDLE, "true",
            "node.dont-reconnect", "false",
            "node.autoconnect", "true",
            "audio.channels", "2",
            "audio.position", "[ FL FR ]",
            NULL),
        &g_out_events,
        &app);

    if (!app.in_stream || !app.out_stream) {
        fprintf(stderr, "atrium-jdspd: failed to create PipeWire streams\n");
        return 1;
    }

    pw_stream_connect(app.in_stream, PW_DIRECTION_INPUT, PW_ID_ANY,
                      PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_RT_PROCESS,
                      params, 1);

    pw_stream_connect(app.out_stream, PW_DIRECTION_OUTPUT, PW_ID_ANY,
                      PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_RT_PROCESS,
                      params, 1);

    pw_main_loop_run(app.loop);
    app.quitting = 1;
    if (ctrl_started) pthread_join(ctrl_tid, NULL);

    if (app.sock_src) pw_loop_destroy_source(l, app.sock_src);
    if (app.listen_fd >= 0) close(app.listen_fd);
    unlink(app.sock_path);
    pw_stream_destroy(app.out_stream);
    pw_stream_destroy(app.in_stream);
    pw_main_loop_destroy(app.loop);
    JamesDSPFree(app.dsp);
    JamesDSPGlobalMemoryDeallocation();
    free(app.dsp);
    pw_deinit();
    return 0;
}
