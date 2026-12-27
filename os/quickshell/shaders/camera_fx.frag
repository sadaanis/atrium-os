#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float fxMode;   // 0..11
    float uTime;    // seconds
    float uMirror;  // 0 or 1
};

layout(binding = 1) uniform sampler2D source;

vec3 thermalPalette(float t) {
    t = clamp(t, 0.0, 1.0);
    vec3 c0 = vec3(0.06, 0.02, 0.25);
    vec3 c1 = vec3(0.55, 0.05, 0.55);
    vec3 c2 = vec3(0.95, 0.35, 0.05);
    vec3 c3 = vec3(1.00, 0.96, 0.35);
    if (t < 0.33) return mix(c0, c1, t / 0.33);
    if (t < 0.66) return mix(c1, c2, (t - 0.33) / 0.33);
    return mix(c2, c3, (t - 0.66) / 0.34);
}

void main() {
    vec2 uv = qt_TexCoord0;
    if (uMirror > 0.5) {
        uv.x = 1.0 - uv.x;
    }

    int mode = int(fxMode + 0.5);
    vec2 p = uv - 0.5;
    float r = length(p);

    if (mode == 1) {
        // Big Head Fisheye
        float f = pow(max(r * 2.0, 0.0001), 0.58) * 0.5;
        uv = clamp(vec2(0.5) + normalize(p + vec2(0.00001)) * f, 0.0, 1.0);
        fragColor = texture(source, uv) * qt_Opacity;
        return;
    } else if (mode == 2) {
        // Tiny Face Pinch
        float f = pow(max(r * 2.0, 0.0001), 1.75) * 0.5;
        uv = clamp(vec2(0.5) + normalize(p + vec2(0.00001)) * f, 0.0, 1.0);
        fragColor = texture(source, uv) * qt_Opacity;
        return;
    } else if (mode == 3) {
        // Vortex Swirl
        float angle = (0.5 - min(r, 0.5)) * 6.5 * sin(uTime * 0.6 + 1.0);
        float s = sin(angle);
        float c = cos(angle);
        vec2 q = vec2(p.x * c - p.y * s, p.x * s + p.y * c);
        uv = clamp(q + 0.5, 0.0, 1.0);
        fragColor = texture(source, uv) * qt_Opacity;
        return;
    } else if (mode == 4) {
        // Mirror Clone
        uv.x = 0.5 - abs(uv.x - 0.5);
        fragColor = texture(source, uv) * qt_Opacity;
        return;
    } else if (mode == 5) {
        // Kaleidoscope
        float a = atan(p.y, p.x);
        float seg = 6.2831853 / 6.0;
        a = abs(mod(a, seg) - seg * 0.5);
        uv = clamp(vec2(cos(a), sin(a)) * r + 0.5, 0.0, 1.0);
        fragColor = texture(source, uv) * qt_Opacity;
        return;
    } else if (mode == 6) {
        // Thermal Vision
        vec3 rgb = texture(source, uv).rgb;
        float lum = dot(rgb, vec3(0.299, 0.587, 0.114));
        fragColor = vec4(thermalPalette(lum), 1.0) * qt_Opacity;
        return;
    } else if (mode == 7) {
        // Retro Pixel
        vec2 grid = vec2(72.0, 48.0);
        uv = (floor(uv * grid) + 0.5) / grid;
        vec3 rgb = floor(texture(source, uv).rgb * 6.0) / 6.0;
        fragColor = vec4(rgb, 1.0) * qt_Opacity;
        return;
    } else if (mode == 8) {
        // VHS Glitch
        float wave = sin(uv.y * 80.0 + uTime * 9.0) * 0.003;
        float bar = step(0.96, sin(uv.y * 12.0 - uTime * 3.0)) * 0.025;
        vec2 uvr = clamp(uv + vec2(0.008 + wave + bar, 0.0), 0.0, 1.0);
        vec2 uvb = clamp(uv + vec2(-0.008 + wave + bar, 0.0), 0.0, 1.0);
        float cr = texture(source, uvr).r;
        float cg = texture(source, clamp(uv + vec2(wave + bar, 0.0), 0.0, 1.0)).g;
        float cb = texture(source, uvb).b;
        float scan = 0.9 + 0.1 * sin(uv.y * 540.0);
        fragColor = vec4(vec3(cr, cg, cb) * scan, 1.0) * qt_Opacity;
        return;
    } else if (mode == 9) {
        // Comic Pop
        vec3 rgb = texture(source, uv).rgb;
        float lum = dot(rgb, vec3(0.299, 0.587, 0.114));
        float q = floor(lum * 4.0) / 3.0;
        rgb = mix(vec3(q), rgb * 1.4, 0.72);
        rgb = floor(rgb * 5.0) / 5.0;
        fragColor = vec4(clamp(rgb, 0.0, 1.0), 1.0) * qt_Opacity;
        return;
    } else if (mode == 10) {
        // Neon Edge
        vec2 eps = vec2(0.0025, 0.0035);
        vec3 c0 = texture(source, uv).rgb;
        vec3 cx = texture(source, clamp(uv + vec2(eps.x, 0.0), 0.0, 1.0)).rgb - c0;
        vec3 cy = texture(source, clamp(uv + vec2(0.0, eps.y), 0.0, 1.0)).rgb - c0;
        float edge = clamp(length(cx) + length(cy), 0.0, 1.0) * 4.2;
        vec3 neon = mix(vec3(0.02, 0.04, 0.09), vec3(0.0, 0.85, 1.0) + c0 * vec3(1.0, 0.2, 0.9), edge);
        fragColor = vec4(neon, 1.0) * qt_Opacity;
        return;
    } else if (mode == 11) {
        // Matrix Night Vision
        vec3 rgb = texture(source, uv).rgb;
        float lum = dot(rgb, vec3(0.299, 0.587, 0.114));
        float scan = 0.82 + 0.18 * sin(uv.y * 420.0 + uTime * 4.0);
        float g = pow(lum, 0.8) * 1.35 * scan;
        fragColor = vec4(vec3(g * 0.15, min(1.0, g), g * 0.25), 1.0) * qt_Opacity;
        return;
    }

    fragColor = texture(source, uv) * qt_Opacity;
}
