#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 uSize;
    float uRadius;
    vec2 uMouse;
    float uHover;
    float uTime;
    float uDark;
    vec4 uTint;
    vec4 uAccent;
};

float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 size = max(uSize, vec2(2.0));
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    vec2 halfSize = size * 0.5;
    float r = clamp(uRadius, 0.0, min(halfSize.x, halfSize.y));

    float d = sdRoundBox(p, halfSize, r);
    // Crisp antialiased outer mask
    float aa = fwidth(d);
    float inside = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    if (inside <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    // Distance inward from the rounded perimeter (0 at rim, positive inside)
    float edgeDist = max(0.0, -d);

    // Analytic normal direction along the rounded-rect bevel
    vec2 q = abs(p) - (halfSize - vec2(r));
    vec2 nAbs = (q.x > 0.0 && q.y > 0.0)
        ? normalize(q)
        : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    vec2 n = nAbs * sign(p + vec2(1e-5));

    // Subtle fluid optical wave along perimeter ONLY when hovered/active
    float angle = atan(n.y, n.x);
    float wave = sin(angle * 3.0 + uTime * 1.4) * 0.5 + 0.5;
    float flow = sin(angle * 2.0 - uTime * 0.9) * 0.5 + 0.5;

    // Soft curved lens bevel (no harsh stacked 1px plastic lines!)
    float bevelWidth = clamp(min(halfSize.x, halfSize.y) * 0.34, 6.0, 14.0);
    float bevel = exp(-edgeDist / (bevelWidth * 0.42));
    float razorRim = 1.0 - smoothstep(0.0, 1.35, edgeDist);

    // Key light from top-left + subtle opposite bounce at bottom-right
    vec2 keyDir = normalize(vec2(-0.62, -0.78));
    float keyLit = max(dot(n, keyDir), 0.0);
    float bounceLit = max(dot(n, -keyDir), 0.0);
    float fresnel = pow(clamp(keyLit * 0.92 + bounceLit * 0.55, 0.0, 1.0), 1.35);

    // Pointer-reactive specular caustic pool
    vec2 mousePos = (uMouse - 0.5) * size;
    float mDist = length(p - mousePos);
    float mRadius = clamp(max(size.x, size.y) * 0.55, 90.0, 320.0);
    float pointerPool = exp(-mDist / (mRadius * 0.48)) * uHover;
    float pointerRim = exp(-mDist / (mRadius * 0.34)) * uHover;

    // Subtle RGB chromatic dispersion strictly inside the refractive bevel
    float prismBand = exp(-abs(edgeDist - 1.4) / 2.6) * (0.28 + 0.55 * fresnel + 0.65 * pointerRim);
    vec3 prism = vec3(
        sin(angle * 2.0 + uTime * 0.8 + 0.0) * 0.5 + 0.5,
        sin(angle * 2.0 + uTime * 0.8 + 2.094) * 0.5 + 0.5,
        sin(angle * 2.0 + uTime * 0.8 + 4.188) * 0.5 + 0.5
    );
    vec3 dispersion = mix(vec3(0.72, 0.88, 1.0), prism, 0.45) * prismBand * (uDark > 0.5 ? 0.22 : 0.16);

    // Crystal-clear vertical optical depth (minimal veil, lets compositor blur shine!)
    float topGrad = smoothstep(0.55, 0.0, qt_TexCoord0.y);
    float bottomGrad = smoothstep(0.70, 1.0, qt_TexCoord0.y);
    float interiorSheen = (topGrad * (uDark > 0.5 ? 0.075 : 0.16) + bottomGrad * 0.03);

    // Compose glass color & alpha (premultiplied for Qt SceneGraph)
    float rimStrength = (uDark > 0.5 ? 0.38 : 0.58)
        * (0.35 + 0.65 * fresnel + 0.22 * wave * uHover);
    float bevelGlow = bevel * (uDark > 0.5 ? 0.10 : 0.14)
        * (0.45 + 0.55 * fresnel + 0.20 * flow * uHover);

    vec3 rimColor = mix(vec3(0.95, 0.98, 1.0), uAccent.rgb, 0.12 + 0.15 * pointerRim);
    vec3 glassRgb = vec3(0.0);
    float outAlpha = 0.0;

    // 1. Subtle clear interior veil + top optical sheen
    vec3 veilRgb = mix(vec3(1.0), uTint.rgb, 0.35);
    float veilA = interiorSheen + pointerPool * (uDark > 0.5 ? 0.065 : 0.09);

    // 2. Soft refractive bevel + crisp 1px Fresnel rim + chromatic prism edge
    vec3 edgeRgb = rimColor * (razorRim * rimStrength + bevelGlow) + dispersion;
    float edgeA = clamp(razorRim * rimStrength + bevelGlow + length(dispersion) * 0.35, 0.0, 0.95);

    // Blend interior & edge cleanly with premultiplied alpha
    glassRgb = veilRgb * veilA + edgeRgb * (0.92 + 0.28 * pointerRim);
    outAlpha = clamp((veilA + edgeA) * inside * qt_Opacity, 0.0, 1.0);
    glassRgb *= inside * qt_Opacity;

    fragColor = vec4(glassRgb, outAlpha);
}
