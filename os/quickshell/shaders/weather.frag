#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    float uCondition;   // 0=Clear, 1=PartlyCloudy, 2=Cloudy, 3=Rain, 4=Thunder, 5=Snow, 6=Fog
    float uIsNight;     // 0.0=Day, 1.0=Night
    float uWindSpeed;   // km/h
    float uWidth;
    float uHeight;
};

float hash21(vec2 p) {
    p = fract(p * vec2(234.34, 435.345));
    p += dot(p, p + 34.23);
    return fract(p.x * p.y);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 5; i++) {
        v += a * noise(p);
        p = rot * p * 2.02 + vec2(1.7, 9.2);
        a *= 0.5;
    }
    return v;
}

float rainLayer(vec2 uv, float scale, float speed, float slant, float t) {
    uv.x += uv.y * slant;
    vec2 st = uv * vec2(scale, scale * 0.22);
    st.y += t * speed;
    vec2 id = floor(st);
    vec2 f = fract(st) - 0.5;
    float n = hash21(id);
    if (n < 0.68) return 0.0;
    float xOff = (n - 0.84) * 1.8;
    float drop = smoothstep(0.09, 0.0, abs(f.x - xOff)) * smoothstep(0.48, -0.2, abs(f.y));
    return drop * (0.4 + 0.6 * fract(n * 19.3));
}

float snowLayer(vec2 uv, float scale, float speed, float t) {
    vec2 st = uv * scale;
    st.y -= t * speed;
    st.x += sin(t * 0.8 + st.y * 0.5) * 0.35;
    vec2 id = floor(st);
    vec2 f = fract(st) - 0.5;
    float n = hash21(id);
    if (n < 0.55) return 0.0;
    vec2 pos = vec2(sin(t * (0.6 + n) + n * 6.28) * 0.25, cos(t * (0.5 + n) + n * 3.14) * 0.25);
    float d = length(f - pos);
    float size = 0.06 + 0.09 * fract(n * 13.7);
    return smoothstep(size, size * 0.15, d);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float aspect = max(1.0, uWidth) / max(1.0, uHeight);
    vec2 p = vec2((uv.x - 0.5) * aspect, uv.y - 0.5);

    int cond = int(round(uCondition));
    float night = clamp(uIsNight, 0.0, 1.0);
    float wind = clamp(uWindSpeed / 30.0, 0.2, 2.2);

    // 1. Base Sky Gradient
    vec3 dayTop = vec3(0.11, 0.42, 0.82);
    vec3 dayMid = vec3(0.24, 0.58, 0.92);
    vec3 dayBot = vec3(0.55, 0.78, 0.98);

    if (cond == 2) { // Cloudy
        dayTop = vec3(0.22, 0.29, 0.40);
        dayMid = vec3(0.35, 0.43, 0.54);
        dayBot = vec3(0.50, 0.58, 0.68);
    } else if (cond == 3) { // Rain
        dayTop = vec3(0.10, 0.16, 0.26);
        dayMid = vec3(0.18, 0.26, 0.38);
        dayBot = vec3(0.28, 0.38, 0.50);
    } else if (cond == 4) { // Thunder
        dayTop = vec3(0.06, 0.08, 0.15);
        dayMid = vec3(0.12, 0.15, 0.25);
        dayBot = vec3(0.20, 0.24, 0.36);
    } else if (cond == 5) { // Snow
        dayTop = vec3(0.24, 0.34, 0.50);
        dayMid = vec3(0.42, 0.53, 0.68);
        dayBot = vec3(0.68, 0.77, 0.88);
    } else if (cond == 6) { // Fog
        dayTop = vec3(0.34, 0.41, 0.49);
        dayMid = vec3(0.52, 0.58, 0.65);
        dayBot = vec3(0.70, 0.75, 0.80);
    }

    vec3 nightTop = vec3(0.03, 0.05, 0.12);
    vec3 nightMid = vec3(0.06, 0.10, 0.22);
    vec3 nightBot = vec3(0.12, 0.18, 0.34);

    vec3 skyTop = mix(dayTop, nightTop, night);
    vec3 skyMid = mix(dayMid, nightMid, night);
    vec3 skyBot = mix(dayBot, nightBot, night);

    vec3 col = mix(skyTop, skyMid, smoothstep(0.0, 0.55, uv.y));
    col = mix(col, skyBot, smoothstep(0.45, 1.0, uv.y));

    // 2. Stars & Aurora at Night (when Clear or Partly Cloudy)
    if (night > 0.1 && (cond == 0 || cond == 1)) {
        vec2 starUV = p * 42.0;
        vec2 sId = floor(starUV);
        vec2 sF = fract(starUV) - 0.5;
        float sN = hash21(sId);
        if (sN > 0.82) {
            float twinkle = 0.55 + 0.45 * sin(uTime * (2.0 + sN * 4.0) + sN * 40.0);
            float star = smoothstep(0.14, 0.01, length(sF)) * twinkle * (1.0 - uv.y * 0.65);
            col += vec3(0.88, 0.93, 1.0) * star * night * (cond == 0 ? 1.0 : 0.55);
        }
        // Subtle aurora ribbon
        float aur = fbm(vec2(p.x * 2.2 + uTime * 0.04, p.y * 3.5));
        float aurMask = smoothstep(0.45, 0.05, abs(uv.y - 0.28 + sin(p.x * 2.0 + uTime * 0.2) * 0.08));
        col += vec3(0.10, 0.65, 0.52) * aur * aurMask * 0.24 * night;
    }

    // 3. Sun & Crepuscular Rays (Day) or Moon Glow (Night)
    vec2 orbPos = vec2(0.28 * aspect, -0.24);
    float dOrb = length(p - orbPos);
    if (cond <= 1) {
        if (night < 0.5) {
            float sunCore = smoothstep(0.11, 0.02, dOrb);
            float sunHalo = exp(-dOrb * 3.2) * 0.65;
            float angle = atan(p.y - orbPos.y, p.x - orbPos.x);
            float rays = pow(max(0.0, 0.5 + 0.5 * sin(angle * 12.0 + uTime * 0.25)), 4.0) * exp(-dOrb * 2.4) * 0.28;
            col += vec3(1.0, 0.92, 0.70) * (sunCore * 0.85 + sunHalo + rays);
        } else {
            float moonCore = smoothstep(0.075, 0.055, dOrb);
            float moonCut = smoothstep(0.068, 0.048, length(p - (orbPos + vec2(0.024, -0.015))));
            float crescent = clamp(moonCore - moonCut * 0.85, 0.0, 1.0);
            float moonGlow = exp(-dOrb * 4.5) * 0.42;
            col += vec3(0.82, 0.89, 1.0) * (crescent * 0.9 + moonGlow);
        }
    }

    // 4. Volumetric FBM Clouds
    float cloudDensity = 0.0;
    if (cond == 0) cloudDensity = 0.18;
    else if (cond == 1) cloudDensity = 0.52;
    else if (cond == 2) cloudDensity = 0.82;
    else if (cond == 3 || cond == 4) cloudDensity = 0.92;
    else if (cond == 5) cloudDensity = 0.65;
    else if (cond == 6) cloudDensity = 0.75;

    vec2 cloudUV1 = vec2(p.x * 1.6 - uTime * 0.025 * wind, p.y * 2.4);
    vec2 cloudUV2 = vec2(p.x * 2.8 - uTime * 0.042 * wind + 4.1, p.y * 3.6 + 1.9);
    float c1 = fbm(cloudUV1);
    float c2 = fbm(cloudUV2);
    float cloudShape = smoothstep(1.0 - cloudDensity, 1.05, c1 * 0.65 + c2 * 0.45);
    float verticalFade = smoothstep(0.95, 0.15, uv.y);
    float clouds = cloudShape * verticalFade;

    vec3 cloudBright = mix(vec3(0.96, 0.98, 1.0), vec3(0.32, 0.38, 0.52), night);
    vec3 cloudShadow = mix(vec3(0.58, 0.66, 0.78), vec3(0.12, 0.16, 0.26), night);
    if (cond == 3 || cond == 4) {
        cloudBright = mix(vec3(0.42, 0.48, 0.58), vec3(0.18, 0.22, 0.32), night);
        cloudShadow = mix(vec3(0.18, 0.22, 0.30), vec3(0.08, 0.10, 0.16), night);
    }
    vec3 cloudColor = mix(cloudShadow, cloudBright, smoothstep(0.2, 0.8, c2));
    col = mix(col, cloudColor, clouds * 0.78);

    // 5. Thunderstorm Lightning Flash & Bolt
    if (cond == 4) {
        float cycle = mod(uTime * 0.85, 5.0);
        float flash = exp(-pow((cycle - 1.2) * 14.0, 2.0)) + 0.6 * exp(-pow((cycle - 1.42) * 18.0, 2.0));
        col += vec3(0.55, 0.65, 0.95) * flash * (0.45 + 0.55 * clouds);

        // Procedural jagged lightning bolt during flash peak
        if (flash > 0.15) {
            float boltX = 0.15 * aspect + (fbm(vec2(uv.y * 8.0, floor(uTime * 2.0))) - 0.5) * 0.22;
            float distBolt = abs(p.x - boltX);
            float bolt = smoothstep(0.012, 0.001, distBolt) * smoothstep(0.85, 0.05, uv.y) * flash;
            col += vec3(0.85, 0.92, 1.0) * bolt * 1.6;
        }
    }

    // 6. Rain Streaks (Rain & Thunderstorm)
    if (cond == 3 || cond == 4) {
        float slant = 0.16 * wind;
        float r1 = rainLayer(p, 18.0, -3.4, slant, uTime);
        float r2 = rainLayer(p + vec2(1.3, 0.7), 28.0, -4.6, slant, uTime);
        float r3 = (cond == 4) ? rainLayer(p + vec2(2.7, 1.4), 38.0, -5.8, slant, uTime) : 0.0;
        float rain = r1 * 0.55 + r2 * 0.38 + r3 * 0.35;
        col += vec3(0.72, 0.84, 0.98) * rain * 0.65;
    }

    // 7. Falling Snowflakes
    if (cond == 5) {
        float s1 = snowLayer(p, 9.0, 0.45, uTime);
        float s2 = snowLayer(p + vec2(2.1, 1.3), 15.0, 0.32, uTime);
        float s3 = snowLayer(p + vec2(5.4, 3.7), 24.0, 0.22, uTime);
        float snow = s1 * 0.75 + s2 * 0.55 + s3 * 0.35;
        col += vec3(0.95, 0.98, 1.0) * snow;
    }

    // 8. Rolling Fog / Mist Banks
    if (cond == 6 || cond == 3) {
        float fogStrength = (cond == 6) ? 0.62 : 0.22;
        float f1 = fbm(vec2(p.x * 1.8 + uTime * 0.05, uv.y * 4.5));
        float f2 = fbm(vec2(p.x * 3.1 - uTime * 0.035 + 3.2, uv.y * 6.0));
        float fogBand = smoothstep(0.15, 0.95, uv.y) * (f1 * 0.6 + f2 * 0.4);
        vec3 fogCol = mix(vec3(0.78, 0.83, 0.89), vec3(0.24, 0.29, 0.38), night);
        col = mix(col, fogCol, fogBand * fogStrength);
    }

    // Subtle vignette for readability of white glass text
    float vig = smoothstep(1.25, 0.35, length(uv - 0.5));
    col *= mix(0.78, 1.0, vig);

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
