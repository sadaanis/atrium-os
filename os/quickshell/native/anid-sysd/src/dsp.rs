//! Atrium OS Native Zero-GUI PipeWire Filter-Chain Audio DSP Engine.
//!
//! Replaces the hidden full Qt6 `jamesdsp` GUI with a ~3 MB native PipeWire
//! `libpipewire-module-filter-chain.so` pipeline (15-band biquad EQ, bass shelf,
//! optional IR convolver, limiter, stereo width, LADSPA reverb & warmth).
//! When `master_enable` is false (default), the filter-chain service is stopped
//! completely so PipeWire routes directly to speakers/AirPods with 0 ms overhead.

use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use crate::crypto::json_escape;
use crate::json::{parse_json, JsonVal};

const EQ_FREQS: [f64; 15] = [
    25.0, 40.0, 63.0, 100.0, 160.0, 250.0, 400.0, 630.0, 1000.0, 1600.0, 2500.0, 4000.0, 6300.0,
    10000.0, 16000.0,
];

fn home_dir() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into()))
}

fn dsp_dir() -> PathBuf {
    home_dir().join(".config/atrium/dsp")
}

fn state_path() -> PathBuf {
    dsp_dir().join("state.json")
}

fn presets_dir() -> PathBuf {
    dsp_dir().join("presets")
}

fn irs_dirs() -> Vec<PathBuf> {
    vec![
        dsp_dir().join("irs"),
        home_dir().join(".config/jamesdsp/irs"),
    ]
}

fn pw_conf_path() -> PathBuf {
    home_dir().join(".config/pipewire/filter-chain/atrium-dsp.conf")
}

fn systemd_unit_path() -> PathBuf {
    home_dir().join(".config/systemd/user/atrium-dsp.service")
}

#[derive(Clone)]
struct DspState {
    master_enable: bool,
    master_postgain: f64,
    master_limthreshold: f64,
    master_limrelease: f64,
    bass_enable: bool,
    bass_maxgain: f64,
    stereowide_enable: bool,
    stereowide_level: f64,
    tube_enable: bool,
    tube_pregain: f64,
    compander_enable: bool,
    crossfeed_enable: bool,
    reverb_enable: bool,
    reverb_wet: f64,
    reverb_decay: f64,
    graphiceq_enable: bool,
    tone_enable: bool,
    tone_eq: String,
    convolver_enable: bool,
    convolver_file: String,
}

impl Default for DspState {
    fn default() -> Self {
        Self {
            master_enable: false,
            master_postgain: 0.0,
            master_limthreshold: -0.5,
            master_limrelease: 60.0,
            bass_enable: false,
            bass_maxgain: 4.0,
            stereowide_enable: false,
            stereowide_level: 50.0,
            tube_enable: false,
            tube_pregain: 100.0,
            compander_enable: false,
            crossfeed_enable: false,
            reverb_enable: false,
            reverb_wet: -10.0,
            reverb_decay: 1.8,
            graphiceq_enable: false,
            tone_enable: true,
            tone_eq: "25.0;40.0;63.0;100.0;160.0;250.0;400.0;630.0;1000.0;1600.0;2500.0;4000.0;6300.0;10000.0;16000.0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0".into(),
            convolver_enable: false,
            convolver_file: String::new(),
        }
    }
}

impl DspState {
    fn to_json(&self) -> String {
        format!(
            "{{\"available\":\"true\",\"backend\":\"pipewire-filter-chain\",\
             \"master_enable\":\"{}\",\"master_postgain\":\"{:.2}\",\"master_limthreshold\":\"{:.2}\",\"master_limrelease\":\"{:.1}\",\
             \"bass_enable\":\"{}\",\"bass_maxgain\":\"{:.2}\",\
             \"stereowide_enable\":\"{}\",\"stereowide_level\":\"{:.1}\",\
             \"tube_enable\":\"{}\",\"tube_pregain\":\"{:.1}\",\
             \"compander_enable\":\"{}\",\"crossfeed_enable\":\"{}\",\
             \"reverb_enable\":\"{}\",\"reverb_wet\":\"{:.2}\",\"reverb_decay\":\"{:.2}\",\
             \"graphiceq_enable\":\"{}\",\"tone_enable\":\"{}\",\"tone_eq\":{},\
             \"convolver_enable\":\"{}\",\"convolver_file\":{}}}",
            self.master_enable,
            self.master_postgain,
            self.master_limthreshold,
            self.master_limrelease,
            self.bass_enable,
            self.bass_maxgain,
            self.stereowide_enable,
            self.stereowide_level,
            self.tube_enable,
            self.tube_pregain,
            self.compander_enable,
            self.crossfeed_enable,
            self.reverb_enable,
            self.reverb_wet,
            self.reverb_decay,
            self.graphiceq_enable,
            self.tone_enable,
            json_escape(&self.tone_eq),
            self.convolver_enable,
            json_escape(&self.convolver_file),
        )
    }

    fn from_json(raw: &str) -> Self {
        let mut s = Self::default();
        let Some(v) = parse_json(raw) else {
            return s;
        };
        let gb = |k: &str, def: bool| -> bool {
            let st = v.get_str(k);
            if st.is_empty() {
                def
            } else {
                st == "true" || st == "1"
            }
        };
        let gf = |k: &str, def: f64| -> f64 {
            let st = v.get_str(k);
            if st.is_empty() {
                def
            } else {
                st.parse::<f64>().unwrap_or(def)
            }
        };
        s.master_enable = gb("master_enable", s.master_enable);
        s.master_postgain = gf("master_postgain", s.master_postgain);
        s.master_limthreshold = gf("master_limthreshold", s.master_limthreshold);
        s.master_limrelease = gf("master_limrelease", s.master_limrelease);
        s.bass_enable = gb("bass_enable", s.bass_enable);
        s.bass_maxgain = gf("bass_maxgain", s.bass_maxgain);
        s.stereowide_enable = gb("stereowide_enable", s.stereowide_enable);
        s.stereowide_level = gf("stereowide_level", s.stereowide_level);
        s.tube_enable = gb("tube_enable", s.tube_enable);
        s.tube_pregain = gf("tube_pregain", s.tube_pregain);
        s.compander_enable = gb("compander_enable", s.compander_enable);
        s.crossfeed_enable = gb("crossfeed_enable", s.crossfeed_enable);
        s.reverb_enable = gb("reverb_enable", s.reverb_enable);
        s.reverb_wet = gf("reverb_wet", s.reverb_wet);
        s.reverb_decay = gf("reverb_decay", s.reverb_decay);
        s.graphiceq_enable = gb("graphiceq_enable", s.graphiceq_enable);
        s.tone_enable = gb("tone_enable", s.tone_enable);
        let eq = v.get_str("tone_eq");
        if !eq.is_empty() {
            s.tone_eq = eq.to_string();
        }
        s.convolver_enable = gb("convolver_enable", s.convolver_enable);
        let cf = v.get_str("convolver_file");
        if !cf.is_empty() {
            s.convolver_file = cf.to_string();
        }
        s
    }

    fn eq_gains(&self) -> [f64; 15] {
        let mut gains = [0.0f64; 15];
        let parts: Vec<&str> = self.tone_eq.split(';').collect();
        if parts.len() >= 30 {
            for i in 0..15 {
                gains[i] = parts[15 + i].trim().parse::<f64>().unwrap_or(0.0).clamp(-15.0, 15.0);
            }
        }
        gains
    }
}

fn load_state() -> DspState {
    if let Ok(raw) = fs::read_to_string(state_path()) {
        return DspState::from_json(&raw);
    }
    DspState::default()
}

fn save_state(s: &DspState) {
    let _ = fs::create_dir_all(dsp_dir());
    let _ = fs::write(state_path(), s.to_json());
}

fn jdsp_conf_path() -> PathBuf {
    home_dir().join(".config/jamesdsp/audio.conf")
}

fn jdsp_bin_path() -> PathBuf {
    home_dir().join(".local/bin/atrium-jdspd")
}

fn write_jamesdsp_conf(s: &DspState) {
    let conf = jdsp_conf_path();
    if let Some(p) = conf.parent() {
        let _ = fs::create_dir_all(p);
    }
    let eq_on = s.tone_enable || s.graphiceq_enable;
    let lim_thr = if s.master_limthreshold > -0.09 { -0.09 } else { s.master_limthreshold.max(-12.0) };
    let lim_rel = s.master_limrelease.clamp(0.15, 300.0);
    let content = format!(
        "master_enable={}\n\
         master_postgain={:.2}\n\
         master_limthreshold={:.2}\n\
         master_limrelease={:.2}\n\
         tone_enable={}\n\
         tone_filtertype=0\n\
         tone_interpolation=0\n\
         tone_eq={}\n\
         graphiceq_enable=false\n\
         bass_enable={}\n\
         bass_maxgain={:.2}\n\
         tube_enable={}\n\
         tube_pregain={:.1}\n\
         compander_enable={}\n\
         compander_granularity=2\n\
         compander_timeconstant=0.22\n\
         compander_time_freq_transforms=0\n\
         compander_response=95.0;200.0;400.0;800.0;1600.0;3400.0;7500.0;0;0;0;0;0;0;0\n\
         stereowide_enable={}\n\
         stereowide_level={:.1}\n\
         crossfeed_enable={}\n\
         crossfeed_mode=0\n\
         reverb_enable={}\n\
         reverb_wet={:.2}\n\
         reverb_decay={:.2}\n\
         convolver_enable={}\n\
         convolver_file={}\n\
         convolver_optimization_mode=0\n\
         convolver_waveform_edit=-80;-100;0;0;0;0\n",
        s.master_enable,
        s.master_postgain.clamp(-15.0, 15.0),
        lim_thr,
        lim_rel,
        eq_on,
        s.tone_eq,
        s.bass_enable,
        s.bass_maxgain.clamp(0.0, 12.0),
        s.tube_enable,
        s.tube_pregain.clamp(0.0, 500.0),
        s.compander_enable,
        s.stereowide_enable,
        s.stereowide_level.clamp(0.0, 100.0),
        s.crossfeed_enable,
        s.reverb_enable,
        s.reverb_wet.clamp(-80.0, 0.0),
        s.reverb_decay.clamp(0.5, 20.0),
        s.convolver_enable && !s.convolver_file.is_empty(),
        s.convolver_file,
    );
    let _ = fs::write(&conf, content);
}

fn ensure_systemd_unit() {
    let unit = systemd_unit_path();
    if let Some(p) = unit.parent() {
        let _ = fs::create_dir_all(p);
    }
    let bin = jdsp_bin_path();
    let content = format!(
        "[Unit]\n\
         Description=Atrium Audio Engine (Headless libjamesdsp, Zero-GUI)\n\
         PartOf=pipewire.service\n\
         After=pipewire.service wireplumber.service\n\n\
         [Service]\n\
         Type=simple\n\
         ExecStart={}\n\
         ExecReload={} --ctl reload\n\
         Restart=on-failure\n\
         RestartSec=2\n\n\
         [Install]\n\
         WantedBy=pipewire.service\n",
        bin.display(),
        bin.display()
    );
    let _ = fs::write(&unit, content);
    let _ = Command::new("systemctl")
        .args(["--user", "daemon-reload"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn wav_num_channels(path: &str) -> u16 {
    let Ok(bytes) = fs::read(path) else {
        return 2;
    };
    if bytes.len() < 44 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return 2;
    }
    let mut off = 12usize;
    while off + 8 <= bytes.len() {
        let id = &bytes[off..off + 4];
        let sz = u32::from_le_bytes([bytes[off + 4], bytes[off + 5], bytes[off + 6], bytes[off + 7]]) as usize;
        if id == b"fmt " && off + 12 <= bytes.len() {
            return u16::from_le_bytes([bytes[off + 10], bytes[off + 11]]);
        }
        off = off.saturating_add(8 + sz + (sz & 1));
    }
    2
}

fn write_pipewire_conf(s: &DspState) {
    let conf = pw_conf_path();
    if let Some(p) = conf.parent() {
        let _ = fs::create_dir_all(p);
    }
    let gains = s.eq_gains();
    let eq_on = s.tone_enable || s.graphiceq_enable;
    let bass_db = if s.bass_enable {
        (s.bass_maxgain * 0.50).clamp(0.0, 9.0)
    } else {
        0.0
    };
    // Automatic headroom pre-gain so boosted EQ/bass bands never slam into the limiter
    let max_pos_band = if eq_on {
        gains.iter().copied().fold(0.0_f64, f64::max)
    } else {
        0.0
    };
    let auto_pre_db = -(max_pos_band + bass_db.max(0.0) * 0.6).min(12.0);
    let pre_lin = 10.0_f64.powf(auto_pre_db / 20.0);
    let post_lin = 10.0_f64.powf(s.master_postgain.clamp(-15.0, 15.0) / 20.0);
    let lim_lin = 10.0_f64.powf(s.master_limthreshold.clamp(-12.0, -0.1) / 20.0);

    let has_caps = Path::new("/usr/lib/ladspa/caps.so").is_file();
    let has_g2reverb = Path::new("/usr/lib/ladspa/g2reverb.so").is_file();
    let has_lsp_lim = Path::new("/usr/lib/ladspa/lsp-plugins-ladspa.so").is_file();
    let convolver_active = s.convolver_enable && !s.convolver_file.is_empty() && Path::new(&s.convolver_file).is_file();
    let ir_is_crossfeed = convolver_active && {
        let low = s.convolver_file.to_lowercase();
        low.contains("crossfeed") || low.contains("hrtf")
    };

    let mut nodes = String::new();
    let mut links = String::new();

    // 0. Automatic Headroom Pre-Gain Trim + 15-Band True 1/3-Octave ISO EQ (Q = 4.318)
    for ch in ["L", "R"] {
        let pre_name = format!("pre_{}", ch);
        nodes.push_str(&format!(
            "                    {{ type = builtin name = {} label = mixer control = {{ \"Gain 1\" = {:.4} }} }}\n",
            pre_name, pre_lin
        ));
        let mut prev = pre_name;
        for i in 0..15 {
            let name = format!("eq_{}_{}", ch, i);
            let g = if eq_on { gains[i] } else { 0.0 };
            nodes.push_str(&format!(
                "                    {{ type = builtin name = {} label = bq_peaking control = {{ \"Freq\" = {:.1} \"Q\" = 4.318 \"Gain\" = {:.2} }} }}\n",
                name, EQ_FREQS[i], g
            ));
            links.push_str(&format!(
                "                    {{ output = \"{}:Out\" input = \"{}:In\" }}\n",
                prev, name
            ));
            prev = name;
        }
        let bass_name = format!("bass_{}", ch);
        nodes.push_str(&format!(
            "                    {{ type = builtin name = {} label = bq_lowshelf control = {{ \"Freq\" = 85.0 \"Q\" = 0.707 \"Gain\" = {:.2} }} }}\n",
            bass_name, bass_db
        ));
        links.push_str(&format!(
            "                    {{ output = \"{}:Out\" input = \"{}:In\" }}\n",
            prev, bass_name
        ));
    }

    let mut prev_l = "bass_L:Out".to_string();
    let mut prev_r = "bass_R:Out".to_string();

    // 2. Optional Vacuum Tube Pre-Amp Warmth (gentle soft saturation, bias=0.0 + 20 Hz DC blocker)
    if s.tube_enable && has_caps {
        let drive_db = (s.tube_pregain.clamp(0.0, 500.0) / 500.0) * 6.0;
        let trim_lin = 10.0_f64.powf((-drive_db * 0.55) / 20.0);
        for (ch, prev) in [("L", &mut prev_l), ("R", &mut prev_r)] {
            let tname = format!("tube_{}", ch);
            let dcname = format!("tube_dc_{}", ch);
            let gname = format!("tube_trim_{}", ch);
            nodes.push_str(&format!(
                "                    {{ type = ladspa name = {} plugin = \"/usr/lib/ladspa/caps.so\" label = Saturate control = {{ \"mode\" = 0 \"gain (dB)\" = {:.2} \"bias\" = 0.0 }} }}\n",
                tname, drive_db
            ));
            nodes.push_str(&format!(
                "                    {{ type = builtin name = {} label = bq_highpass control = {{ \"Freq\" = 20.0 \"Q\" = 0.707 }} }}\n",
                dcname
            ));
            nodes.push_str(&format!(
                "                    {{ type = builtin name = {} label = mixer control = {{ \"Gain 1\" = {:.4} }} }}\n",
                gname, trim_lin
            ));
            links.push_str(&format!(
                "                    {{ output = \"{}\" input = \"{}:in\" }}\n",
                prev, tname
            ));
            links.push_str(&format!(
                "                    {{ output = \"{}:out\" input = \"{}:In\" }}\n",
                tname, dcname
            ));
            links.push_str(&format!(
                "                    {{ output = \"{}:Out\" input = \"{}:In 1\" }}\n",
                dcname, gname
            ));
            *prev = format!("{}:Out", gname);
        }
    }

    // 3. Optional Gentle Dynamic Compander (LADSPA CAPS CompressX2)
    if s.compander_enable && has_caps {
        let rel_norm = ((s.master_limrelease.clamp(20.0, 300.0) - 20.0) / 280.0).clamp(0.10, 1.0);
        nodes.push_str(&format!(
            "                    {{ type = ladspa name = comp plugin = \"/usr/lib/ladspa/caps.so\" label = CompressX2 control = {{ \"measure\" = 1 \"mode\" = 1 \"threshold\" = 0.65 \"strength\" = 0.22 \"attack\" = 0.30 \"release\" = {:.3} \"gain (dB)\" = 0.5 }} }}\n",
            rel_norm
        ));
        links.push_str(&format!(
            "                    {{ output = \"{}\" input = \"comp:in.l\" }}\n\
             {sp}                    {{ output = \"{}\" input = \"comp:in.r\" }}\n",
            prev_l, prev_r, sp = ""
        ));
        prev_l = "comp:out.l".to_string();
        prev_r = "comp:out.r".to_string();
    }

    // 4. Optional Bauer BS2B Binaural Crossfeed (unity-normalized 0.72+0.28, skipped if HRTF IR active)
    if s.crossfeed_enable && !ir_is_crossfeed {
        nodes.push_str(
            "                    { type = builtin name = xf_lp_L label = bq_lowpass control = { \"Freq\" = 700.0 \"Q\" = 0.707 } }\n\
             {sp}                    { type = builtin name = xf_lp_R label = bq_lowpass control = { \"Freq\" = 700.0 \"Q\" = 0.707 } }\n\
             {sp}                    { type = builtin name = xf_dly_L label = delay config = { max-delay = 0.01 } control = { \"Delay (s)\" = 0.00025 } }\n\
             {sp}                    { type = builtin name = xf_dly_R label = delay config = { max-delay = 0.01 } control = { \"Delay (s)\" = 0.00025 } }\n\
             {sp}                    { type = builtin name = xf_mix_L label = mixer control = { \"Gain 1\" = 0.72 \"Gain 2\" = 0.28 } }\n\
             {sp}                    { type = builtin name = xf_mix_R label = mixer control = { \"Gain 1\" = 0.72 \"Gain 2\" = 0.28 } }\n"
                .replace("{sp}", "")
                .as_str(),
        );
        links.push_str(&format!(
            "                    {{ output = \"{l}\" input = \"xf_mix_L:In 1\" }}\n\
             {sp}                    {{ output = \"{l}\" input = \"xf_lp_L:In\" }}\n\
             {sp}                    {{ output = \"xf_lp_L:Out\" input = \"xf_dly_L:In\" }}\n\
             {sp}                    {{ output = \"xf_dly_L:Out\" input = \"xf_mix_R:In 2\" }}\n\
             {sp}                    {{ output = \"{r}\" input = \"xf_mix_R:In 1\" }}\n\
             {sp}                    {{ output = \"{r}\" input = \"xf_lp_R:In\" }}\n\
             {sp}                    {{ output = \"xf_lp_R:Out\" input = \"xf_dly_R:In\" }}\n\
             {sp}                    {{ output = \"xf_dly_R:Out\" input = \"xf_mix_L:In 2\" }}\n",
            l = prev_l, r = prev_r, sp = ""
        ));
        prev_l = "xf_mix_L:Out".to_string();
        prev_r = "xf_mix_R:Out".to_string();
    }

    // 5. Optional Stereo Stage Widening (Mid/Side matrix)
    if s.stereowide_enable {
        let w = (s.stereowide_level.clamp(0.0, 100.0) / 100.0) * 0.28;
        nodes.push_str(&format!(
            "                    {{ type = builtin name = wide_L label = mixer control = {{ \"Gain 1\" = {:.4} \"Gain 2\" = {:.4} }} }}\n\
             {sp}                    {{ type = builtin name = wide_R label = mixer control = {{ \"Gain 1\" = {:.4} \"Gain 2\" = {:.4} }} }}\n",
            1.0 + w, -w, 1.0 + w, -w, sp = ""
        ));
        links.push_str(&format!(
            "                    {{ output = \"{l}\" input = \"wide_L:In 1\" }}\n\
             {sp}                    {{ output = \"{r}\" input = \"wide_L:In 2\" }}\n\
             {sp}                    {{ output = \"{r}\" input = \"wide_R:In 1\" }}\n\
             {sp}                    {{ output = \"{l}\" input = \"wide_R:In 2\" }}\n",
            l = prev_l, r = prev_r, sp = ""
        ));
        prev_l = "wide_L:Out".to_string();
        prev_r = "wide_R:Out".to_string();
    }

    // 6. Optional Acoustic Reverb Chamber (LADSPA G2reverb stereo)
    if s.reverb_enable && has_g2reverb {
        let decay = s.reverb_decay.clamp(1.0, 20.0);
        let tail = s.reverb_wet.clamp(-80.0, 0.0);
        let refl = (tail - 3.0).clamp(-80.0, 0.0);
        nodes.push_str(&format!(
            "                    {{ type = ladspa name = reverb plugin = \"/usr/lib/ladspa/g2reverb.so\" label = G2reverb control = {{ \"Room size\" = 48.0 \"Reverb time\" = {:.2} \"Input BW\" = 0.72 \"Damping\" = 0.45 \"Dry sound\" = 0.0 \"Reflections\" = {:.2} \"Reverb tail\" = {:.2} }} }}\n",
            decay, refl, tail
        ));
        links.push_str(&format!(
            "                    {{ output = \"{l}\" input = \"reverb:In L\" }}\n\
             {sp}                    {{ output = \"{r}\" input = \"reverb:In R\" }}\n",
            l = prev_l, r = prev_r, sp = ""
        ));
        prev_l = "reverb:Out L".to_string();
        prev_r = "reverb:Out R".to_string();
    }

    // 7. Optional Native PipeWire IR Convolver (true 4-channel [LL, LR, RL, RR] matrix!)
    if convolver_active {
        let nch = wav_num_channels(&s.convolver_file);
        if nch >= 4 {
            for (name, ch_idx) in [("conv_LL", 0), ("conv_LR", 1), ("conv_RL", 2), ("conv_RR", 3)] {
                nodes.push_str(&format!(
                    "                    {{ type = builtin name = {} label = convolver config = {{ filename = {} channel = {} }} }}\n",
                    name, json_escape(&s.convolver_file), ch_idx
                ));
            }
            nodes.push_str(
                "                    { type = builtin name = conv_mix_L label = mixer control = { \"Gain 1\" = 0.7071 \"Gain 2\" = 0.7071 } }\n\
                 {sp}                    { type = builtin name = conv_mix_R label = mixer control = { \"Gain 1\" = 0.7071 \"Gain 2\" = 0.7071 } }\n"
                    .replace("{sp}", "")
                    .as_str(),
            );
            links.push_str(&format!(
                "                    {{ output = \"{l}\" input = \"conv_LL:In\" }}\n\
                 {sp}                    {{ output = \"{l}\" input = \"conv_LR:In\" }}\n\
                 {sp}                    {{ output = \"{r}\" input = \"conv_RL:In\" }}\n\
                 {sp}                    {{ output = \"{r}\" input = \"conv_RR:In\" }}\n\
                 {sp}                    {{ output = \"conv_LL:Out\" input = \"conv_mix_L:In 1\" }}\n\
                 {sp}                    {{ output = \"conv_RL:Out\" input = \"conv_mix_L:In 2\" }}\n\
                 {sp}                    {{ output = \"conv_LR:Out\" input = \"conv_mix_R:In 1\" }}\n\
                 {sp}                    {{ output = \"conv_RR:Out\" input = \"conv_mix_R:In 2\" }}\n",
                l = prev_l, r = prev_r, sp = ""
            ));
            prev_l = "conv_mix_L:Out".to_string();
            prev_r = "conv_mix_R:Out".to_string();
        } else {
            let r_ch = if nch >= 2 { 1 } else { 0 };
            for (ch, ch_idx, prev) in [("L", 0, &mut prev_l), ("R", r_ch, &mut prev_r)] {
                let conv_name = format!("conv_{}", ch);
                nodes.push_str(&format!(
                    "                    {{ type = builtin name = {} label = convolver config = {{ filename = {} channel = {} }} }}\n",
                    conv_name,
                    json_escape(&s.convolver_file),
                    ch_idx
                ));
                links.push_str(&format!(
                    "                    {{ output = \"{}\" input = \"{}:In\" }}\n",
                    prev, conv_name
                ));
                *prev = format!("{}:Out", conv_name);
            }
        }
    }

    // 8. Master Post-Gain + True Lookahead Stereo Limiter (lsp-plugins-ladspa, fallback soft clamp)
    for (ch, prev) in [("L", &mut prev_l), ("R", &mut prev_r)] {
        let gain_name = format!("gain_{}", ch);
        nodes.push_str(&format!(
            "                    {{ type = builtin name = {} label = mixer control = {{ \"Gain 1\" = {:.4} }} }}\n",
            gain_name, post_lin
        ));
        links.push_str(&format!(
            "                    {{ output = \"{}\" input = \"{}:In 1\" }}\n",
            prev, gain_name
        ));
        *prev = format!("{}:Out", gain_name);
    }

    let outputs_cfg = if has_lsp_lim {
        let rel_ms = s.master_limrelease.clamp(20.0, 200.0);
        nodes.push_str(&format!(
            "                    {{ type = ladspa name = lim plugin = \"/usr/lib/ladspa/lsp-plugins-ladspa.so\" label = \"http://lsp-plug.in/plugins/ladspa/limiter_stereo\" control = {{ \"Bypass\" = 0.0 \"Input gain (G)\" = 1.0 \"Output gain (G)\" = 1.0 \"Threshold (G)\" = {:.4} \"Lookahead (ms)\" = 5.0 \"Attack time (ms)\" = 3.0 \"Release time (ms)\" = {:.1} \"Stereo linking (%)\" = 100.0 \"Gain boost\" = 0.0 \"Automatic level regulation\" = 1.0 }} }}\n",
            lim_lin, rel_ms
        ));
        links.push_str(&format!(
            "                    {{ output = \"{}\" input = \"lim:Input L\" }}\n\
             {sp}                    {{ output = \"{}\" input = \"lim:Input R\" }}\n",
            prev_l, prev_r, sp = ""
        ));
        "[ \"lim:Output L\" \"lim:Output R\" ]"
    } else {
        for (ch, prev) in [("L", &prev_l), ("R", &prev_r)] {
            let clamp_name = format!("lim_{}", ch);
            nodes.push_str(&format!(
                "                    {{ type = builtin name = {} label = clamp control = {{ \"Min\" = {:.4} \"Max\" = {:.4} }} }}\n",
                clamp_name, -lim_lin, lim_lin
            ));
            links.push_str(&format!(
                "                    {{ output = \"{}\" input = \"{}:In\" }}\n",
                prev, clamp_name
            ));
        }
        "[ \"lim_L:Out\" \"lim_R:Out\" ]"
    };

    let conf_text = format!(
        "# Generated by Atrium OS Native PipeWire Audio DSP (Studio-grade, zero Qt GUI)\n\
         context.properties = {{\n\
             log.level = 0\n\
         }}\n\
         context.spa-libs = {{\n\
             audio.convert.* = audioconvert/libspa-audioconvert\n\
             support.*       = support/libspa-support\n\
         }}\n\
         context.modules = [\n\
             {{ name = libpipewire-module-rt args = {{ nice.level = -11 }} flags = [ ifexists nofail ] }}\n\
             {{ name = libpipewire-module-protocol-native }}\n\
             {{ name = libpipewire-module-client-node }}\n\
             {{ name = libpipewire-module-adapter }}\n\
             {{\n\
                 name = libpipewire-module-filter-chain\n\
                 args = {{\n\
                     node.description = \"Atrium Audio Engine\"\n\
                     media.name       = \"Atrium Audio Engine\"\n\
                     filter.graph = {{\n\
                         nodes = [\n\
         {}\
                         ]\n\
                         links = [\n\
         {}\
                         ]\n\
                         inputs  = [ \"pre_L:In 1\" \"pre_R:In 1\" ]\n\
                         outputs = {}\n\
                     }}\n\
                     capture.props = {{\n\
                         node.name      = \"atrium_dsp_sink\"\n\
                         media.class    = Audio/Sink\n\
                         audio.channels = 2\n\
                         audio.position = [ FL FR ]\n\
                         priority.session = 1500\n\
                     }}\n\
                     playback.props = {{\n\
                         node.name      = \"atrium_dsp_playback\"\n\
                         node.passive   = true\n\
                         audio.channels = 2\n\
                         audio.position = [ FL FR ]\n\
                     }}\n\
                 }}\n\
             }}\n\
         ]\n",
        nodes, links, outputs_cfg
    );
    let _ = fs::write(&conf, conf_text);
}

fn find_dsp_node_id() -> Option<String> {
    let out = Command::new("pw-dump").output().ok()?;
    let txt = String::from_utf8_lossy(&out.stdout);
    let JsonVal::Arr(arr) = parse_json(&txt)? else {
        return None;
    };
    for item in arr {
        if item.get_str("type") != "PipeWire:Interface:Node" {
            continue;
        }
        if let Some(info) = item.get("info") {
            if let Some(props) = info.get("props") {
                if props.get_str("node.name") == "atrium_dsp_sink" {
                    let id = item.get_i64("id");
                    if id > 0 {
                        return Some(id.to_string());
                    }
                }
            }
        }
    }
    None
}

fn is_dsp_active() -> bool {
    Command::new("systemctl")
        .args(["--user", "is-active", "--quiet", "atrium-dsp.service"])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn apply_live_or_restart(s: &DspState, _structural: bool) {
    // Always ensure legacy full-GUI jamesdsp.service stays stopped!
    let _ = Command::new("systemctl")
        .args(["--user", "stop", "jamesdsp.service"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    write_jamesdsp_conf(s);
    ensure_systemd_unit();

    if !s.master_enable {
        let _ = Command::new(jdsp_bin_path())
            .args(["--ctl", "bypass 1"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        let _ = Command::new("systemctl")
            .args(["--user", "disable", "--now", "atrium-dsp.service"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        return;
    }

    if !is_dsp_active() {
        let _ = Command::new("systemctl")
            .args(["--user", "enable", "--now", "atrium-dsp.service"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        return;
    }

    // Live zero-glitch reload over atrium-jdspd Unix control socket
    let ok = Command::new(jdsp_bin_path())
        .args(["--ctl", "reload"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|st| st.success())
        .unwrap_or(false);
    if !ok {
        let _ = Command::new("systemctl")
            .args(["--user", "restart", "atrium-dsp.service"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

fn builtin_presets() -> BTreeMap<&'static str, ([f64; 15], bool, f64, f64)> {
    let mut m = BTreeMap::new();
    m.insert("Flat / Neutral", ([0.0; 15], false, 0.0, 0.0));
    m.insert(
        "Bass Master",
        (
            [5.5, 6.0, 5.0, 3.5, 1.5, 0.0, -0.5, 0.0, 0.5, 1.0, 1.5, 2.0, 2.0, 1.5, 1.0],
            true,
            6.5,
            -1.0,
        ),
    );
    m.insert(
        "Warm Tube Acoustic",
        (
            [2.5, 3.0, 2.5, 1.8, 1.0, 0.5, 0.0, 0.2, 0.8, 1.2, 1.5, 1.2, 0.8, 0.5, 0.2],
            true,
            3.5,
            0.0,
        ),
    );
    m.insert(
        "Vocal & Clarity",
        (
            [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 2.0, 3.0, 3.5, 3.5, 3.0, 2.0, 1.5, 1.0, 0.5],
            false,
            0.0,
            0.0,
        ),
    );
    m.insert(
        "Immersive Cinema",
        (
            [4.5, 5.0, 4.0, 2.0, 0.5, 0.0, 0.5, 1.5, 2.0, 2.5, 2.5, 3.0, 3.5, 3.0, 2.0],
            true,
            5.0,
            -1.0,
        ),
    );
    m.insert(
        "Club & EDM",
        (
            [6.0, 6.5, 5.0, 2.5, 0.0, -1.0, -0.5, 0.5, 1.5, 2.5, 3.5, 4.0, 4.5, 4.0, 3.0],
            true,
            7.0,
            -1.5,
        ),
    );
    m
}

fn format_tone_eq(gains: &[f64; 15]) -> String {
    let freqs: Vec<String> = EQ_FREQS.iter().map(|f| format!("{:.1}", f)).collect();
    let gs: Vec<String> = gains.iter().map(|g| format!("{:.1}", g)).collect();
    format!("{};{}", freqs.join(";"), gs.join(";"))
}

struct IrsItem {
    name: String,
    path: String,
    size: u64,
}

fn list_irs() -> Vec<IrsItem> {
    let mut seen_names = std::collections::HashSet::new();
    let mut out = Vec::new();
    for dir in irs_dirs() {
        if let Ok(rd) = fs::read_dir(&dir) {
            for e in rd.flatten() {
                let p = e.path();
                if let Some(ext) = p.extension().and_then(|s| s.to_str()) {
                    let low = ext.to_lowercase();
                    if low == "wav" || low == "irs" || low == "flac" {
                        let name = p
                            .file_name()
                            .and_then(|s| s.to_str())
                            .unwrap_or("")
                            .to_string();
                        if name.is_empty() || !seen_names.insert(name.clone()) {
                            continue;
                        }
                        let size = fs::metadata(&p).map(|m| m.len()).unwrap_or(0);
                        out.push(IrsItem {
                            name,
                            path: p.to_string_lossy().into_owned(),
                            size,
                        });
                    }
                }
            }
        }
    }
    out.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    out
}

fn apply_param(s: &mut DspState, key: &str, val: &str) -> bool {
    let b = val == "true" || val == "1";
    let f = val.parse::<f64>().unwrap_or(0.0);
    match key {
        "master_enable" => { s.master_enable = b; true }
        "master_postgain" => { s.master_postgain = f; false }
        "master_limthreshold" => { s.master_limthreshold = f; false }
        "master_limrelease" => { s.master_limrelease = f; false }
        "bass_enable" => { s.bass_enable = b; false }
        "bass_maxgain" => { s.bass_maxgain = f; false }
        "stereowide_enable" => { s.stereowide_enable = b; true }
        "stereowide_level" => { s.stereowide_level = f; false }
        "tube_enable" => { s.tube_enable = b; true }
        "tube_pregain" => { s.tube_pregain = f; false }
        "compander_enable" => { s.compander_enable = b; true }
        "crossfeed_enable" => { s.crossfeed_enable = b; true }
        "reverb_enable" => { s.reverb_enable = b; true }
        "reverb_wet" => { s.reverb_wet = f; false }
        "reverb_decay" => { s.reverb_decay = f; false }
        "graphiceq_enable" => { s.graphiceq_enable = b; false }
        "tone_enable" => { s.tone_enable = b; false }
        "tone_eq" => { s.tone_eq = val.to_string(); false }
        "convolver_enable" => { s.convolver_enable = b; true }
        "convolver_file" => { s.convolver_file = val.to_string(); true }
        _ => false,
    }
}

pub fn run(args: &[String]) {
    let cmd = args.first().map(|s| s.as_str()).unwrap_or("get");
    match cmd {
        "get" => {
            let mut s = load_state();
            if s.master_enable && !is_dsp_active() {
                s.master_enable = false;
            }
            println!("{}", s.to_json());
        }
        "set" => {
            let key = args.get(1).map(|s| s.as_str()).unwrap_or("");
            let val = args.get(2).map(|s| s.as_str()).unwrap_or("");
            let mut s = load_state();
            let structural = apply_param(&mut s, key, val);
            save_state(&s);
            apply_live_or_restart(&s, structural);
            println!("{{\"ok\":true}}");
        }
        "set_batch" => {
            let mut s = load_state();
            let mut structural = false;
            for kv in args.iter().skip(1) {
                if let Some((k, v)) = kv.split_once('=') {
                    if apply_param(&mut s, k.trim(), v.trim()) {
                        structural = true;
                    }
                }
            }
            save_state(&s);
            apply_live_or_restart(&s, structural);
            println!("{{\"ok\":true}}");
        }
        "presets" => {
            let mut names: Vec<String> = builtin_presets().keys().map(|k| k.to_string()).collect();
            if let Ok(rd) = fs::read_dir(presets_dir()) {
                for e in rd.flatten() {
                    if let Some(stem) = e.path().file_stem().and_then(|s| s.to_str()) {
                        if !names.iter().any(|n| n == stem) {
                            names.push(stem.to_string());
                        }
                    }
                }
            }
            let arr: Vec<String> = names.iter().map(|n| json_escape(n)).collect();
            println!("[{}]", arr.join(","));
        }
        "apply_preset" => {
            let name = args.get(1).map(|s| s.as_str()).unwrap_or("Flat / Neutral");
            let mut s = load_state();
            let mut structural = false;
            let custom_path = presets_dir().join(format!("{}.json", name));
            if custom_path.is_file() {
                if let Ok(raw) = fs::read_to_string(&custom_path) {
                    let was_on = s.master_enable;
                    s = DspState::from_json(&raw);
                    s.master_enable = was_on;
                    structural = true;
                }
            } else if let Some((gains, bass_on, bass_gain, post_db)) = builtin_presets().get(name) {
                let is_flat = name.eq_ignore_ascii_case("Flat / Neutral");
                s.tone_enable = !is_flat;
                s.graphiceq_enable = false;
                s.tone_eq = format_tone_eq(gains);
                s.bass_enable = *bass_on;
                s.bass_maxgain = *bass_gain;
                s.master_postgain = *post_db;
                // Reset all coloring effects so presets (especially Flat / Neutral) are honest & clean!
                s.tube_enable = false;
                s.compander_enable = false;
                s.crossfeed_enable = false;
                s.stereowide_enable = false;
                s.reverb_enable = false;
                s.convolver_enable = false;
                structural = true;
            }
            save_state(&s);
            if s.master_enable {
                apply_live_or_restart(&s, structural);
            }
            println!("{{\"ok\":true}}");
        }
        "save_preset" => {
            let name = args.get(1).map(|s| s.as_str()).unwrap_or("").trim();
            if !name.is_empty() {
                let s = load_state();
                let _ = fs::create_dir_all(presets_dir());
                let safe: String = name
                    .chars()
                    .filter(|c| c.is_alphanumeric() || *c == ' ' || *c == '-' || *c == '_' || *c == '&')
                    .collect();
                if !safe.is_empty() {
                    let _ = fs::write(presets_dir().join(format!("{}.json", safe)), s.to_json());
                }
            }
            println!("{{\"ok\":true}}");
        }
        "list_irs" => {
            let arr: Vec<String> = list_irs()
                .iter()
                .map(|it| {
                    format!(
                        "{{\"name\":{},\"path\":{},\"size\":{}}}",
                        json_escape(&it.name),
                        json_escape(&it.path),
                        it.size
                    )
                })
                .collect();
            println!("[{}]", arr.join(","));
        }
        "set_irs" => {
            let target = args.get(1).map(|s| s.as_str()).unwrap_or("");
            let mut s = load_state();
            s.convolver_file = target.to_string();
            s.convolver_enable = !target.is_empty();
            save_state(&s);
            if s.master_enable {
                apply_live_or_restart(&s, true);
            }
            println!("{{\"ok\":true}}");
        }
        "import_irs" => {
            let src = args.get(1).map(|s| s.as_str()).unwrap_or("");
            let src_p = Path::new(src);
            if src_p.is_file() {
                let dst_dir = dsp_dir().join("irs");
                let _ = fs::create_dir_all(&dst_dir);
                if let Some(fname) = src_p.file_name() {
                    let dst = dst_dir.join(fname);
                    let _ = fs::copy(src_p, &dst);
                    let mut s = load_state();
                    s.convolver_file = dst.to_string_lossy().into_owned();
                    s.convolver_enable = true;
                    save_state(&s);
                    if s.master_enable {
                        apply_live_or_restart(&s, true);
                    }
                }
            }
            println!("{{\"ok\":true}}");
        }
        _ => println!("{{\"ok\":false,\"error\":\"unknown dsp subcommand\"}}"),
    }
}
