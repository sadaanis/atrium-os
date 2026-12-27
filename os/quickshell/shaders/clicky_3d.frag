#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    float uRms;
    float uMode;    // 0=idle, 1=listening, 2=thinking, 3=speaking/pointing
    float uYaw;     // radians (-0.7 .. 0.7)
    float uPitch;   // radians (-0.5 .. 0.5)
    float uBlink;   // 0..1
    vec4 uAccent;
};

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float sdSphere(vec3 p, float r) {
    return length(p) - r;
}

float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(1e-4, k1);
}

// Smooth union for organic visor blend
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// Rotate point into Clicky head-gaze local space
vec3 toHeadSpace(vec3 p) {
    p.y -= sin(uTime * 2.4) * 0.04;
    p.yz *= rot2(uPitch);
    p.xz *= rot2(uYaw);
    return p;
}

// Returns vec2(dist, matId): 1=body, 2=visor, 3=eyes, 4=orbit_ring
vec2 mapScene(vec3 p) {
    vec3 q = toHeadSpace(p);

    // 1. Main spherical body + subtle acoustic ripple
    float ripple = sin(q.y * 9.0 + uTime * 5.0) * cos(q.x * 9.0 - uTime * 3.8);
    float amp = 0.008 + clamp(uRms, 0.0, 1.0) * 0.032;
    float dBody = sdEllipsoid(q, vec3(0.52, 0.49, 0.51)) + ripple * amp;
    vec2 res = vec2(dBody, 1.0);

    // 2. Glossy recessed visor cap on front face
    vec3 pv = q - vec3(0.0, 0.03, 0.36);
    float dVisor = sdEllipsoid(pv, vec3(0.36, 0.20, 0.19));
    if (dVisor < res.x) {
        res = vec2(dVisor, 2.0);
    }

    // 3. Expressive 3D eyes inside visor (blinks via Y scale)
    float eyeH = mix(0.095, 0.014, uBlink) * (uMode > 1.5 && uMode < 2.5 ? 0.80 : 1.0) + clamp(uRms * 0.03, 0.0, 0.03);
    vec3 peL = q - vec3(-0.145, 0.038, 0.495);
    vec3 peR = q - vec3( 0.145, 0.038, 0.495);
    float dEyes = min(
        sdEllipsoid(peL, vec3(0.056, eyeH, 0.055)),
        sdEllipsoid(peR, vec3(0.056, eyeH, 0.055))
    );
    if (dEyes < res.x) {
        res = vec2(dEyes, 3.0);
    }

    // 4. Orbiting 3D halo ring + spinning satellite nodes
    float spin = (uMode > 1.5 && uMode < 2.5) ? (uTime * 3.8) : (uTime * 1.1);
    vec3 pr = p;
    pr.xy *= rot2(0.32);
    pr.yz *= rot2(0.58 + 0.18 * sin(uTime * 1.3));
    pr.xz *= rot2(spin);
    float dRing = sdTorus(pr, vec2(0.76, 0.022));
    // Two glowing energy beads riding along the 3D torus
    float dBead1 = sdSphere(pr - vec3(0.76, 0.0, 0.0), 0.058);
    float dBead2 = sdSphere(pr - vec3(-0.76, 0.0, 0.0), 0.048);
    float dOrb = min(dRing, min(dBead1, dBead2));
    if (dOrb < res.x) {
        res = vec2(dOrb, 4.0);
    }

    return res;
}

vec3 calcNormal(vec3 p) {
    const vec2 e = vec2(0.0022, -0.0022);
    return normalize(
        e.xyy * mapScene(p + e.xyy).x +
        e.yyx * mapScene(p + e.yyx).x +
        e.yxy * mapScene(p + e.yxy).x +
        e.xxx * mapScene(p + e.xxx).x
    );
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;
    uv.y = -uv.y; // flip Qt Y-down to Y-up 3D space

    vec3 ro = vec3(0.0, 0.0, 2.55);
    vec3 rd = normalize(vec3(uv, -1.72));

    float t = 0.0;
    float matId = 0.0;
    bool hit = false;
    float minDist = 1e6;

    for (int i = 0; i < 48; ++i) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        minDist = min(minDist, h.x);
        if (h.x < 0.0025) {
            matId = h.y;
            hit = true;
            break;
        }
        t += h.x * 0.92;
        if (t > 4.6) break;
    }

    vec3 accent = uAccent.rgb;
    vec3 teal = vec3(0.32, 0.94, 0.86);
    float dUV = length(uv);

    // Soft outer plasma glow behind 3D model
    float glow = exp(-minDist * 7.5) * (0.36 + clamp(uRms, 0.0, 1.0) * 0.65);
    vec3 glowCol = mix(accent, teal, 0.35 + 0.25 * sin(uTime * 2.0));
    vec3 outCol = glowCol * glow;
    float alpha = glow * smoothstep(1.0, 0.68, dUV);

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 N = calcNormal(p);
        vec3 V = -rd;
        vec3 L1 = normalize(vec3(-0.7, 0.85, 0.9));
        vec3 L2 = normalize(vec3(0.8, -0.5, 0.6));

        float diff1 = max(dot(N, L1), 0.0);
        float diff2 = max(dot(N, L2), 0.0);
        vec3 H1 = normalize(L1 + V);
        float spec = pow(max(dot(N, H1), 0.0), 48.0);
        float fresnel = pow(1.0 - clamp(dot(N, V), 0.0, 1.0), 2.3);

        if (matId < 1.5) {
            // Iridescent 3D body shell
            vec3 base = mix(vec3(0.10, 0.13, 0.24), accent * 0.68, 0.55);
            vec3 rim = mix(accent, teal, 0.4 + 0.4 * sin(p.y * 4.5 - uTime * 2.8));
            outCol = base * (0.42 + diff1 * 0.72 + diff2 * 0.25)
                   + rim * fresnel * (1.25 + clamp(uRms, 0.0, 1.0) * 1.4)
                   + vec3(0.88, 0.95, 1.0) * spec * 0.55;
            alpha = 1.0;
        } else if (matId < 2.5) {
            // Deep obsidian visor glass with sharp reflection
            outCol = vec3(0.03, 0.04, 0.08) * (0.7 + diff1 * 0.4)
                   + accent * fresnel * 0.55
                   + vec3(0.92, 0.96, 1.0) * spec * 0.95;
            alpha = 1.0;
        } else if (matId < 3.5) {
            // Emissive expressive eyes
            vec3 eyeCol = (uMode > 0.5 && uMode < 1.5) ? teal : mix(vec3(0.85, 0.96, 1.0), teal, 0.35);
            outCol = eyeCol * (1.25 + clamp(uRms, 0.0, 1.0) * 0.8);
            alpha = 1.0;
        } else {
            // Orbiting energy ring + satellite orbs
            vec3 orbCol = mix(accent, teal, 0.5 + 0.5 * sin(uTime * 3.0 + p.x * 3.0));
            outCol = orbCol * (0.85 + diff1 * 0.45 + fresnel * 0.7) + vec3(1.0) * spec * 0.4;
            alpha = 0.96;
        }
    }

    alpha = clamp(alpha, 0.0, 1.0) * qt_Opacity;
    fragColor = vec4(outCol * alpha, alpha);
}
