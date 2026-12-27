// ╭──────────────────────────────────────────────────────────────────────────╮
// │   A T R I U M   A I   E N G I N E   ( C + + 2 0 )                        │
// │   Ultra-lightweight native C++20 KWS, VAD & idle memory/VRAM supervisor  │
// │   Links directly to libsherpa-onnx-c-api.so, libportaudio.so, libcurl.so │
// │   Replaces idle Python daemon (~150 MB RSS) with ~14 MB native C++20 KWS │
// ╰──────────────────────────────────────────────────────────────────────────╯

#include <sherpa-onnx/c-api/c-api.h>
#include <portaudio.h>
#include <curl/curl.h>

#include <atomic>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <mutex>
#include <sstream>
#include <string>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace fs = std::filesystem;

static std::atomic<bool> g_running{true};

static void sig_handler(int) {
    g_running.store(false);
}

static std::string get_env_or(const char* key, const std::string& fallback) {
    const char* v = std::getenv(key);
    return (v && *v) ? std::string(v) : fallback;
}

static fs::path hermes_home() {
    std::string home = get_env_or("HOME", "/tmp");
    return fs::path(get_env_or("HERMES_HOME", home + "/.hermes"));
}

static fs::path runtime_dir() {
    std::string rt = get_env_or("XDG_RUNTIME_DIR", "/run/user/" + std::to_string(getuid()));
    return fs::path(rt);
}

static std::string read_file_str(const fs::path& p) {
    std::ifstream in(p, std::ios::in | std::ios::binary);
    if (!in) return {};
    std::ostringstream ss;
    ss << in.rdbuf();
    return ss.str();
}

static std::string trim_str(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n'\"");
    if (a == std::string::npos) return {};
    size_t b = s.find_last_not_of(" \t\r\n'\"");
    return s.substr(a, b - a + 1);
}

static std::string unix_socket_rpc(const fs::path& sock_path, const std::string& payload_json, int timeout_sec = 4) {
    int fd = ::socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return {};

    struct timeval tv{};
    tv.tv_sec = timeout_sec;
    tv.tv_usec = 0;
    ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::strncpy(addr.sun_path, sock_path.c_str(), sizeof(addr.sun_path) - 1);

    if (::connect(fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) < 0) {
        ::close(fd);
        return {};
    }

    std::string msg = payload_json + "\n";
    (void)::send(fd, msg.data(), msg.size(), 0);

    std::string out;
    char buf[4096];
    while (true) {
        ssize_t n = ::recv(fd, buf, sizeof(buf), 0);
        if (n <= 0) break;
        out.append(buf, static_cast<size_t>(n));
        if (!out.empty() && out.back() == '\n') break;
    }
    ::close(fd);
    return out;
}

struct ConfigSnapshot {
    int idle_offload_minutes = 3;
    std::string tts_provider = "supertonic";
    std::string stt_provider = "sherpa_qwen3";
    std::string llm_provider = "custom";
    std::string llm_base_url = "http://127.0.0.1:8089/v1";
    bool wake_enabled = true;
    std::string wake_phrase = "hey anid";
};

static ConfigSnapshot read_config_snapshot() {
    ConfigSnapshot snap;
    std::string raw = read_file_str(hermes_home() / "config.yaml");
    if (raw.empty()) return snap;

    std::istringstream ss(raw);
    std::string line;
    std::string top_sec;
    while (std::getline(ss, line)) {
        if (line.empty()) continue;
        size_t indent = line.find_first_not_of(' ');
        if (indent == std::string::npos) continue;
        std::string t = line.substr(indent);
        if (t.empty() || t[0] == '#') continue;

        if (indent == 0 && t.back() == ':') {
            top_sec = t.substr(0, t.size() - 1);
            continue;
        }
        if (indent == 2) {
            auto colon = t.find(':');
            if (colon == std::string::npos) continue;
            std::string key = trim_str(t.substr(0, colon));
            std::string val = trim_str(t.substr(colon + 1));
            if (top_sec == "agent" && key == "idle_offload_minutes") {
                try {
                    snap.idle_offload_minutes = std::max(0, std::stoi(val));
                } catch (...) {}
            } else if (top_sec == "tts" && key == "provider" && !val.empty()) {
                snap.tts_provider = val;
            } else if (top_sec == "stt" && key == "provider" && !val.empty()) {
                snap.stt_provider = val;
            } else if (top_sec == "model" && key == "provider" && !val.empty()) {
                snap.llm_provider = val;
            } else if (top_sec == "model" && key == "base_url" && !val.empty()) {
                snap.llm_base_url = val;
            } else if (top_sec == "wake_word" && key == "enabled" && !val.empty()) {
                snap.wake_enabled = (val == "true" || val == "1" || val == "yes");
            } else if (top_sec == "wake_word" && key == "phrase" && !val.empty()) {
                snap.wake_phrase = val;
            }
        }
    }
    return snap;
}

static bool is_local_llm(const ConfigSnapshot& cfg) {
    if (cfg.llm_provider != "custom" && cfg.llm_provider != "local") return false;
    return cfg.llm_base_url.find("127.0.0.1:8089") != std::string::npos ||
           cfg.llm_base_url.find("localhost:8089") != std::string::npos;
}

static bool pidfile_is_alive(const fs::path& pidfile) {
    std::string s = trim_str(read_file_str(pidfile));
    if (s.empty()) return false;
    try {
        pid_t pid = static_cast<pid_t>(std::stoi(s));
        return pid > 1 && ::kill(pid, 0) == 0;
    } catch (...) {
        return false;
    }
}

static void stop_pidfile_process(const fs::path& pidfile) {
    std::string s = trim_str(read_file_str(pidfile));
    if (s.empty()) return;
    try {
        pid_t pid = static_cast<pid_t>(std::stoi(s));
        if (pid > 1 && ::kill(pid, 0) == 0) {
            ::kill(pid, SIGTERM);
            for (int i = 0; i < 20; ++i) {
                if (::kill(pid, 0) != 0) break;
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            }
            if (::kill(pid, 0) == 0) ::kill(pid, SIGKILL);
        }
    } catch (...) {}
    std::error_code ec;
    fs::remove(pidfile, ec);
}

static bool is_python_daemon_running(const fs::path& h_home, const fs::path& rt_dir) {
    if (pidfile_is_alive(h_home / "state" / "anid-daemon.pid")) return true;
    if (pidfile_is_alive(rt_dir / "anid-daemon.pid")) return true;
    fs::path sock = rt_dir / "anid-assistant.sock";
    if (fs::exists(sock)) {
        std::string pong = unix_socket_rpc(sock, "{\"cmd\":\"ping\"}", 1);
        if (!pong.empty()) return true;
    }
    return false;
}

static void hibernate_python_daemon(const fs::path& h_home, const fs::path& rt_dir) {
    fs::path sock = rt_dir / "anid-assistant.sock";
    if (fs::exists(sock)) {
        (void)unix_socket_rpc(sock, "{\"cmd\":\"offload_idle\"}", 3);
    }
    stop_pidfile_process(h_home / "state" / "anid-daemon.pid");
    stop_pidfile_process(rt_dir / "anid-daemon.pid");
    std::error_code ec;
    if (fs::exists(sock, ec)) {
        fs::remove(sock, ec);
    }
}

static void spawn_python_daemon_detached(const fs::path& h_home) {
    std::string home = get_env_or("HOME", "/tmp");
    fs::path script = fs::path(home) / ".config/quickshell/scripts/anid_daemon.py";
    if (!fs::exists(script)) return;

    fs::path log_dir = h_home / "logs";
    std::error_code ec;
    fs::create_directories(log_dir, ec);
    fs::path log_file = log_dir / "anid-daemon.log";

    pid_t pid = ::fork();
    if (pid == 0) {
        (void)::setsid();
        int null_fd = ::open("/dev/null", O_RDONLY);
        if (null_fd >= 0) {
            ::dup2(null_fd, STDIN_FILENO);
            ::close(null_fd);
        }
        int log_fd = ::open(log_file.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (log_fd >= 0) {
            ::dup2(log_fd, STDOUT_FILENO);
            ::dup2(log_fd, STDERR_FILENO);
            ::close(log_fd);
        }
        std::string s_path = script.string();
        char* const argv[] = {const_cast<char*>(s_path.c_str()), nullptr};
        ::execv(s_path.c_str(), argv);
        ::_exit(127);
    }
}

// ── NATIVE C++20 SHERPA-ONNX KEYWORD SPOTTER + PORTAUDIO VAD ENGINE ─────────

struct NativeKwsContext {
    const SherpaOnnxKeywordSpotter* spotter = nullptr;
    const SherpaOnnxOnlineStream* stream = nullptr;
    int input_sr = 48000;
    std::atomic<bool> triggered{false};
    std::string matched_keyword;
    std::mutex mtx;

    void reset_engine() {
        std::lock_guard<std::mutex> lock(mtx);
        if (stream) {
            SherpaOnnxDestroyOnlineStream(stream);
            stream = nullptr;
        }
        if (spotter) {
            SherpaOnnxDestroyKeywordSpotter(spotter);
            spotter = nullptr;
        }
        triggered.store(false);
        matched_keyword.clear();
    }

    ~NativeKwsContext() {
        reset_engine();
    }
};

// Prefer .int8.onnx quantized KWS models (<6 MB total) for minimal idle RAM!
static std::string find_glob_onnx(const fs::path& dir, const std::string& prefix) {
    std::error_code ec;
    if (!fs::is_directory(dir, ec)) return {};
    std::string fp32_fallback;
    for (const auto& entry : fs::directory_iterator(dir, ec)) {
        std::string name = entry.path().filename().string();
        if (name.rfind(prefix, 0) == 0 && entry.path().extension() == ".onnx") {
            if (name.find(".int8.onnx") != std::string::npos) {
                return entry.path().string();
            }
            fp32_fallback = entry.path().string();
        }
    }
    return fp32_fallback;
}

static bool init_native_kws(NativeKwsContext& ctx, const fs::path& kws_dir, const fs::path& keywords_file) {
    ctx.reset_engine();
    std::string encoder = find_glob_onnx(kws_dir, "encoder-");
    std::string decoder = find_glob_onnx(kws_dir, "decoder-");
    std::string joiner = find_glob_onnx(kws_dir, "joiner-");
    std::string tokens = (kws_dir / "tokens.txt").string();
    std::string kw_path = keywords_file.string();

    if (encoder.empty() || decoder.empty() || joiner.empty() || !fs::exists(tokens)) {
        return false;
    }

    SherpaOnnxKeywordSpotterConfig cfg{};
    cfg.feat_config.sample_rate = 16000;
    cfg.feat_config.feature_dim = 80;
    cfg.model_config.transducer.encoder = encoder.c_str();
    cfg.model_config.transducer.decoder = decoder.c_str();
    cfg.model_config.transducer.joiner = joiner.c_str();
    cfg.model_config.tokens = tokens.c_str();
    cfg.model_config.num_threads = 1;
    cfg.model_config.provider = "cpu";
    cfg.model_config.debug = 0;
    cfg.max_active_paths = 4;
    cfg.num_trailing_blanks = 1;
    cfg.keywords_score = 1.8f;
    cfg.keywords_threshold = 0.14f;
    if (fs::exists(keywords_file)) {
        cfg.keywords_file = kw_path.c_str();
    }

    std::lock_guard<std::mutex> lock(ctx.mtx);
    ctx.spotter = SherpaOnnxCreateKeywordSpotter(&cfg);
    if (!ctx.spotter) return false;
    ctx.stream = SherpaOnnxCreateKeywordStream(ctx.spotter);
    return ctx.stream != nullptr;
}

static int pa_kws_callback(
    const void* input_buffer,
    void* /*output_buffer*/,
    unsigned long frames_per_buffer,
    const PaStreamCallbackTimeInfo* /*time_info*/,
    PaStreamCallbackFlags /*status_flags*/,
    void* user_data
) {
    auto* ctx = static_cast<NativeKwsContext*>(user_data);
    if (!input_buffer || !ctx || ctx->triggered.load()) return paContinue;

    const auto* in = static_cast<const float*>(input_buffer);
    std::vector<float> pcm16k;
    if (ctx->input_sr == 48000) {
        size_t n_out = frames_per_buffer / 3;
        pcm16k.resize(n_out);
        for (size_t i = 0; i < n_out; ++i) {
            pcm16k[i] = (in[i * 3] + in[i * 3 + 1] + in[i * 3 + 2]) * (1.0f / 3.0f);
        }
    } else if (ctx->input_sr == 16000) {
        pcm16k.assign(in, in + frames_per_buffer);
    } else {
        size_t n_out = std::max<size_t>(1, static_cast<size_t>(std::llround(frames_per_buffer * 16000.0 / ctx->input_sr)));
        pcm16k.resize(n_out);
        for (size_t i = 0; i < n_out; ++i) {
            double pos = (static_cast<double>(i) * (frames_per_buffer - 1)) / std::max<size_t>(1, n_out - 1);
            size_t idx = static_cast<size_t>(pos);
            double frac = pos - idx;
            float s0 = in[idx];
            float s1 = in[std::min<size_t>(frames_per_buffer - 1, idx + 1)];
            pcm16k[i] = static_cast<float>(s0 + frac * (s1 - s0));
        }
    }

    // RMS noise gate: skip KWS decoding when ambient RMS < 0.010
    double sum_sq = 0.0;
    for (float v : pcm16k) sum_sq += static_cast<double>(v) * v;
    double rms = pcm16k.empty() ? 0.0 : std::sqrt(sum_sq / pcm16k.size());
    if (rms < 0.010) return paContinue;

    std::lock_guard<std::mutex> lock(ctx->mtx);
    if (!ctx->spotter || !ctx->stream) return paContinue;
    SherpaOnnxOnlineStreamAcceptWaveform(ctx->stream, 16000, pcm16k.data(), static_cast<int32_t>(pcm16k.size()));
    while (SherpaOnnxIsKeywordStreamReady(ctx->spotter, ctx->stream)) {
        SherpaOnnxDecodeKeywordStream(ctx->spotter, ctx->stream);
        const SherpaOnnxKeywordResult* res = SherpaOnnxGetKeywordResult(ctx->spotter, ctx->stream);
        if (res && res->keyword && std::strlen(res->keyword) > 0) {
            ctx->matched_keyword = res->keyword;
            ctx->triggered.store(true);
            SherpaOnnxResetKeywordStream(ctx->spotter, ctx->stream);
            SherpaOnnxDestroyKeywordResult(res);
            break;
        }
        if (res) SherpaOnnxDestroyKeywordResult(res);
    }
    return paContinue;
}

class NativeKwsRunner {
public:
    bool active() const { return pa_stream_ != nullptr; }

    bool start(const fs::path& h_home) {
        if (pa_stream_) return true;
        fs::path kws_dir = h_home / "cache/wakewords/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01";
        fs::path active_kw = h_home / "cache/wakewords/active_keywords.txt";
        fs::path kw_file = fs::exists(active_kw) ? active_kw : (kws_dir / "keywords.txt");
        if (!init_native_kws(ctx_, kws_dir, kw_file)) {
            return false;
        }
        if (!pa_inited_) {
            if (Pa_Initialize() != paNoError) {
                ctx_.reset_engine();
                return false;
            }
            pa_inited_ = true;
        }

        PaDeviceIndex dev = Pa_GetDefaultInputDevice();
        if (dev == paNoDevice) {
            ctx_.reset_engine();
            return false;
        }
        const PaDeviceInfo* info = Pa_GetDeviceInfo(dev);
        // Prefer PipeWire's native 48 kHz clock to avoid continuous 44.1 -> 48 kHz resampling on Mic1.
        int sr = 48000;
        if (info && info->defaultSampleRate >= 48000.0) {
            sr = static_cast<int>(info->defaultSampleRate);
        }
        ctx_.input_sr = sr;
        unsigned long frames = static_cast<unsigned long>((sr * 80) / 1000); // 80ms chunks

        PaStreamParameters in_params{};
        in_params.device = dev;
        in_params.channelCount = 1;
        in_params.sampleFormat = paFloat32;
        in_params.suggestedLatency = info ? info->defaultHighInputLatency : 0.1;

        PaError err = Pa_OpenStream(
            &pa_stream_,
            &in_params,
            nullptr,
            static_cast<double>(sr),
            frames,
            paClipOff,
            pa_kws_callback,
            &ctx_
        );
        if (err != paNoError || !pa_stream_) {
            pa_stream_ = nullptr;
            ctx_.reset_engine();
            return false;
        }
        if (Pa_StartStream(pa_stream_) != paNoError) {
            Pa_CloseStream(pa_stream_);
            pa_stream_ = nullptr;
            ctx_.reset_engine();
            return false;
        }
        return true;
    }

    void stop() {
        if (pa_stream_) {
            Pa_StopStream(pa_stream_);
            Pa_CloseStream(pa_stream_);
            pa_stream_ = nullptr;
        }
        ctx_.reset_engine();
    }

    bool poll_triggered(std::string& matched_out) {
        if (!ctx_.triggered.load()) return false;
        std::lock_guard<std::mutex> lock(ctx_.mtx);
        matched_out = ctx_.matched_keyword;
        ctx_.triggered.store(false);
        return true;
    }

    ~NativeKwsRunner() {
        stop();
        if (pa_inited_) {
            Pa_Terminate();
            pa_inited_ = false;
        }
    }

private:
    NativeKwsContext ctx_;
    PaStream* pa_stream_ = nullptr;
    bool pa_inited_ = false;
};

// ── SINGLE-INSTANCE FLOCK GUARD ─────────────────────────────────────────────

static int acquire_watchdog_lock(const fs::path& rt_dir) {
    fs::path lock_path = rt_dir / "anid-ai-engine.lock";
    int fd = ::open(lock_path.c_str(), O_CREAT | O_RDWR, 0600);
    if (fd < 0) return -1;
    if (::flock(fd, LOCK_EX | LOCK_NB) != 0) {
        ::close(fd);
        return -1;
    }
    (void)::ftruncate(fd, 0);
    std::string pid_str = std::to_string(::getpid()) + "\n";
    (void)::write(fd, pid_str.data(), pid_str.size());
    return fd;
}

// ── IDLE VRAM & MEMORY WATCHDOG + NATIVE C++20 KWS SUPERVISOR ───────────────

static int run_watchdog() {
    std::signal(SIGINT, sig_handler);
    std::signal(SIGTERM, sig_handler);
    std::signal(SIGCHLD, SIG_IGN); // auto-reap spawned anid_daemon.py children

    fs::path h_home = hermes_home();
    fs::path rt_dir = runtime_dir();

    int lock_fd = acquire_watchdog_lock(rt_dir);
    if (lock_fd < 0) {
        // Another anid-ai-engine --watchdog is already running cleanly.
        return 0;
    }

    fs::path state_file = rt_dir / "anid-state.json";
    fs::path sock_path = rt_dir / "anid-assistant.sock";
    fs::path ov_pidfile = h_home / "state" / "omnivoice-server.pid";
    fs::path zonos_pidfile = h_home / "state" / "zonos3-server.pid";
    fs::path llm_pidfile = h_home / "state" / "llama-server.pid";
    fs::path vllm_pidfile = h_home / "state" / "vllm-server.pid";

    NativeKwsRunner native_kws;
    auto last_active = std::chrono::steady_clock::now();
    auto last_kws_retry = std::chrono::steady_clock::now() - std::chrono::seconds(60);
    bool offloaded_for_current_idle = false;
    int tick = 0;

    while (g_running.load()) {
        // Fast 250ms poll when native KWS is actively listening for instant wakeword handoff;
        // slow 2s poll when Python daemon is active or wakeword is disabled.
        std::this_thread::sleep_for(
            native_kws.active() ? std::chrono::milliseconds(250) : std::chrono::milliseconds(1000)
        );
        if (!g_running.load()) break;

        // Check for wakeword trigger first!
        std::string matched;
        if (native_kws.active() && native_kws.poll_triggered(matched)) {
            native_kws.stop();
            spawn_python_daemon_detached(h_home);
            // Wait up to 6s for Python daemon socket and immediately trigger PTT listening
            for (int i = 0; i < 40 && g_running.load(); ++i) {
                std::this_thread::sleep_for(std::chrono::milliseconds(150));
                if (fs::exists(sock_path)) {
                    std::string resp = unix_socket_rpc(sock_path, "{\"cmd\":\"ptt_start\"}", 2);
                    if (!resp.empty()) break;
                }
            }
            last_active = std::chrono::steady_clock::now();
            offloaded_for_current_idle = false;
            continue;
        }

        // Run heavier filesystem/config checks every ~3 seconds
        tick++;
        if (native_kws.active() && (tick % 12) != 0) continue;
        if (!native_kws.active() && (tick % 3) != 0) continue;

        ConfigSnapshot cfg = read_config_snapshot();
        bool daemon_up = is_python_daemon_running(h_home, rt_dir);

        // If Python daemon started on demand (e.g. Super+Z or Assistant window), immediately yield mic
        if (daemon_up && native_kws.active()) {
            native_kws.stop();
            last_active = std::chrono::steady_clock::now();
            offloaded_for_current_idle = false;
        }

        // 1. Stop unused TTS servers immediately
        if (cfg.tts_provider != "omnivoice" && fs::exists(ov_pidfile)) {
            stop_pidfile_process(ov_pidfile);
        }
        if (cfg.tts_provider != "zonos3" && fs::exists(zonos_pidfile)) {
            stop_pidfile_process(zonos_pidfile);
        }

        // 2. If LLM provider is cloud (not local), ensure local LLM servers are stopped immediately
        if (!is_local_llm(cfg)) {
            if (fs::exists(llm_pidfile)) stop_pidfile_process(llm_pidfile);
            if (fs::exists(vllm_pidfile)) stop_pidfile_process(vllm_pidfile);
        }

        // 3. When Python daemon is hibernated (0 MB Python RAM), run native C++20 KWS if wake-word enabled
        if (!daemon_up) {
            if (cfg.wake_enabled && !native_kws.active()) {
                auto since_retry = std::chrono::duration_cast<std::chrono::seconds>(
                    std::chrono::steady_clock::now() - last_kws_retry
                ).count();
                if (since_retry >= 15) {
                    last_kws_retry = std::chrono::steady_clock::now();
                    (void)native_kws.start(h_home);
                }
            } else if (!cfg.wake_enabled && native_kws.active()) {
                native_kws.stop();
            }
            continue;
        }

        // 4. Python daemon is running — check if assistant is currently active
        std::string st = read_file_str(state_file);
        bool busy = st.find("\"phase\": \"listening\"") != std::string::npos ||
                    st.find("\"phase\":\"listening\"") != std::string::npos ||
                    st.find("\"phase\": \"thinking\"") != std::string::npos ||
                    st.find("\"phase\":\"thinking\"") != std::string::npos ||
                    st.find("\"phase\": \"responding\"") != std::string::npos ||
                    st.find("\"phase\":\"responding\"") != std::string::npos ||
                    st.find("\"phase\": \"speaking\"") != std::string::npos ||
                    st.find("\"phase\":\"speaking\"") != std::string::npos ||
                    st.find("\"tts_speaking\": true") != std::string::npos ||
                    st.find("\"stt_listening\": true") != std::string::npos;

        if (busy) {
            last_active = std::chrono::steady_clock::now();
            offloaded_for_current_idle = false;
            continue;
        }

        if (cfg.idle_offload_minutes <= 0) {
            continue;
        }

        auto idle_secs = std::chrono::duration_cast<std::chrono::seconds>(
            std::chrono::steady_clock::now() - last_active
        ).count();

        if (idle_secs >= static_cast<long>(cfg.idle_offload_minutes) * 60 && !offloaded_for_current_idle) {
            offloaded_for_current_idle = true;
            if (fs::exists(llm_pidfile)) stop_pidfile_process(llm_pidfile);
            if (fs::exists(vllm_pidfile)) stop_pidfile_process(vllm_pidfile);
            if (fs::exists(ov_pidfile)) stop_pidfile_process(ov_pidfile);
            if (fs::exists(zonos_pidfile)) stop_pidfile_process(zonos_pidfile);

            // Hibernate the 148 MB Python daemon completely; native C++20 KWS takes over on next tick!
            hibernate_python_daemon(h_home, rt_dir);
        }
    }

    native_kws.stop();
    ::close(lock_fd);
    return 0;
}

int main(int argc, char** argv) {
    std::string mode = (argc > 1) ? argv[1] : "--watchdog";

    if (mode == "--version" || mode == "-v") {
        std::cout << "{\"engine\":\"anid-ai-engine\",\"lang\":\"c++20\",\"sherpa_onnx\":true,\"native_kws_handoff\":true,\"ok\":true}\n";
        return 0;
    }

    if (mode == "--status") {
        fs::path h_home = hermes_home();
        fs::path rt_dir = runtime_dir();
        ConfigSnapshot cfg = read_config_snapshot();
        bool daemon_up = is_python_daemon_running(h_home, rt_dir);
        std::cout << "{\"engine\":\"anid-ai-engine\",\"lang\":\"c++20\",\"daemon_running\":"
                  << (daemon_up ? "true" : "false")
                  << ",\"wake_enabled\":" << (cfg.wake_enabled ? "true" : "false")
                  << ",\"idle_offload_minutes\":" << cfg.idle_offload_minutes
                  << ",\"ok\":true}\n";
        return 0;
    }

    if (mode == "--offload-now") {
        fs::path h_home = hermes_home();
        fs::path rt_dir = runtime_dir();
        stop_pidfile_process(h_home / "state" / "omnivoice-server.pid");
        stop_pidfile_process(h_home / "state" / "zonos3-server.pid");
        stop_pidfile_process(h_home / "state" / "llama-server.pid");
        stop_pidfile_process(h_home / "state" / "vllm-server.pid");
        hibernate_python_daemon(h_home, rt_dir);
        std::cout << "{\"ok\":true,\"hibernated_python_daemon\":true}\n";
        return 0;
    }

    if (mode == "--kws-test") {
        fs::path h_home = hermes_home();
        fs::path kws_dir = h_home / "cache/wakewords/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01";
        fs::path active_kw = h_home / "cache/wakewords/active_keywords.txt";
        fs::path kw_file = (argc > 2) ? fs::path(argv[2]) : (fs::exists(active_kw) ? active_kw : (kws_dir / "keywords.txt"));
        NativeKwsContext ctx;
        bool ok = init_native_kws(ctx, kws_dir, kw_file);
        std::cout << "{\"ok\":" << (ok ? "true" : "false")
                  << ",\"model_dir\":\"" << kws_dir.string()
                  << "\",\"keywords_file\":\"" << kw_file.string() << "\"}\n";
        return ok ? 0 : 1;
    }

    return run_watchdog();
}
