#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace {
    inline float3 mod289(float3 x) { return x - floor(x * (1.0f / 289.0f)) * 289.0f; }
    inline float2 mod289(float2 x) { return x - floor(x * (1.0f / 289.0f)) * 289.0f; }
    inline float3 permute(float3 x) { return mod289(((x * 34.0f) + 1.0f) * x); }

    // 2D Simplex noise for original v0.20 high-latitude night aurora curtains.
    float snoise(float2 v) {
        const float4 C = float4(
            0.211324865405187f,
            0.366025403784439f,
            -0.577350269189626f,
            0.024390243902439f
        );
        float2 i = floor(v + dot(v, C.yy));
        float2 x0 = v - i + dot(i, C.xx);
        float2 i1 = (x0.x > x0.y) ? float2(1.0f, 0.0f) : float2(0.0f, 1.0f);
        float4 x12 = x0.xyxy + C.xxzz;
        x12.xy -= i1;

        i = mod289(i);
        float3 p = permute(permute(i.y + float3(0.0f, i1.y, 1.0f)) + i.x + float3(0.0f, i1.x, 1.0f));
        float3 m = max(0.5f - float3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0f);
        m = m * m;
        m = m * m;

        float3 x = 2.0f * fract(p * C.www) - 1.0f;
        float3 h = abs(x) - 0.5f;
        float3 ox = floor(x + 0.5f);
        float3 a0 = x - ox;
        m *= 1.79284291400159f - 0.85373472095314f * (a0 * a0 + h * h);

        float3 g;
        g.x = a0.x * x0.x + h.x * x0.y;
        g.yz = a0.yz * x12.xz + h.yz * x12.yw;
        return 130.0f * dot(m, g);
    }

    inline float2 rotate2d(float2 p, float angle) {
        float c = cos(angle);
        float s = sin(angle);
        return float2(p.x * c - p.y * s, p.x * s + p.y * c);
    }

    inline float sdRoundedBox(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + float2(r);
        return min(max(q.x, q.y), 0.0f) + length(max(q, float2(0.0f))) - r;
    }

    // Optical gamut guard: preserves vivid celestial cyan, gold, sapphire, indigo, and rose
    // while strictly preventing any muddy HSV purple crossover in H in [260 deg, 310 deg].
    inline half3 clampSafeCosmicSpectrum(half3 rgb) {
        float3 c = clamp(float3(rgb), 0.0f, 1.0f);
        if (c.g <= c.r && c.g <= c.b) {
            float peak = max(c.r, c.b);
            if (peak > 0.12f) {
                float delta = peak - c.g;
                float sat = delta / peak;
                bool inBluePurple = (c.r - c.g) * 3.0f >= (c.b - c.g) * 0.85f;
                bool inRedPurple  = (c.b - c.g) * 6.0f >= (c.r - c.g) * 3.90f;
                if (sat > 0.40f && inBluePurple && inRedPurple) {
                    if (c.b >= c.r) {
                        c.g = max(c.g, c.b * 0.56f);
                        c.r = min(c.r, c.g + (c.b - c.g) * 0.24f);
                    } else {
                        c.b = min(c.b, c.g + (c.r - c.g) * 0.34f);
                        c.g = max(c.g, c.r * 0.24f);
                    }
                }
            }
        }
        return half3(clamp(c, 0.0f, 1.0f));
    }


    // MARK: - Original v0.20 / v0.21 Obsidian Night Aurora Evaluator (Preserved 100% Intact for Free Default `.aurora`)
    half4 evaluateV20AuroraHealthField(
        float2 uv,
        float time,
        float health,
        half3 accentRGB,
        float isDark,
        float scanBoost
    ) {
        float radius = length(uv);
        float outerMask = 1.0f - smoothstep(0.58f, 0.995f, radius);
        if (outerMask <= 0.001f) {
            return half4(0.0h);
        }

        float clampedHealth = clamp(health, 0.0f, 1.0f);
        float boost = clamp(scanBoost, 0.0f, 1.0f);
        float omega = mix(0.24f, 0.11f, clampedHealth) + boost * 0.08f;
        float phase = time * omega;

        float2 p1 = rotate2d(uv * 0.86f, phase * 0.48f)
                  + float2(cos(phase * 0.72f) * 0.34f, sin(phase * 0.58f) * 0.28f);
        float n1 = snoise(p1);

        float2 warp = float2(n1 * 0.46f, -n1 * 0.40f);
        float2 p2 = rotate2d(uv * 1.42f + warp, -phase * 0.42f)
                  + float2(sin(phase * 0.54f) * 0.26f, cos(phase * 0.68f) * 0.26f);
        float n2 = snoise(p2);

        float2 p3 = rotate2d(uv * 2.15f + float2(n2 * 0.38f, n1 * 0.32f), phase * 0.32f)
                  + float2(cos(phase * 0.42f) * 0.20f, -sin(phase * 0.48f) * 0.20f);
        float n3 = snoise(p3);
        float silkFilament = pow(clamp(1.0f - abs(n3), 0.0f, 1.0f), 3.1f);

        float fbm = clamp(0.50f + 0.36f * n1 + 0.25f * n2 + 0.10f * n3, 0.0f, 1.0f);
        float curtain = pow(smoothstep(0.34f, 0.86f, fbm), 1.05f);

        float2 emeraldLobePos = float2(cos(phase * 0.76f - 0.5f) * 0.36f, sin(phase * 0.62f - 0.5f) * 0.30f - 0.08f);
        float emeraldLobe = exp(-dot(uv - emeraldLobePos, uv - emeraldLobePos) * 2.45f);

        float2 nebulaLobePos = float2(cos(phase * 0.64f + 2.4f) * 0.38f, sin(phase * 0.72f + 2.4f) * 0.32f + 0.06f);
        float nebulaLobe = exp(-dot(uv - nebulaLobePos, uv - nebulaLobePos) * 2.65f);

        float2 roseGlintPos = float2(cos(-phase * 0.52f + 1.1f) * 0.46f, sin(-phase * 0.58f + 1.1f) * 0.40f);
        float roseGlint = exp(-dot(uv - roseGlintPos, uv - roseGlintPos) * 4.20f);

        float rimCaustic = smoothstep(0.42f, 0.78f, radius) * (1.0f - smoothstep(0.79f, 0.98f, radius));

        float rawEnergy = curtain * 0.62f
                        + emeraldLobe * 0.44f
                        + nebulaLobe * 0.40f
                        + roseGlint * 0.24f
                        + rimCaustic * (0.20f + curtain * 0.34f)
                        + silkFilament * curtain * 0.30f;

        float clarityEnergy = smoothstep(0.12f, 0.96f, rawEnergy);
        float centerWindow = mix(0.68f, 1.0f, smoothstep(0.06f, 0.54f, radius));
        float healthLum = mix(0.82f, 1.0f, clampedHealth) + boost * 0.12f;
        float peakAlpha = (isDark > 0.5f) ? 0.68f : 0.42f;
        float alpha = clamp(clarityEnergy * outerMask * centerWindow * peakAlpha * healthLum, 0.0f, peakAlpha);

        float2 flowDir = rotate2d(uv, phase * 0.30f);
        float spectrumCoord = clamp(
            0.48f
            + flowDir.x * 0.42f
            - flowDir.y * 0.26f
            + n1 * 0.22f
            + (nebulaLobe - emeraldLobe) * 0.26f,
            0.0f,
            1.0f
        );

        half3 auroraRGB;
        if (isDark > 0.5f) {
            half3 cEmerald = half3(0.176h, 0.831h, 0.749h); // #2DD4BF
            half3 cMint    = half3(0.204h, 0.827h, 0.600h); // #34D399
            half3 cIce     = half3(0.220h, 0.741h, 0.973h); // #38BDF8
            half3 cBlue    = half3(0.376h, 0.647h, 0.980h); // #60A5FA
            half3 cIndigo  = half3(0.506h, 0.549h, 0.973h); // #818CF8
            half3 cViolet  = half3(0.455h, 0.545h, 0.980h); // Safe Nebula Indigo
            half3 cRose    = half3(0.957h, 0.447h, 0.640h); // Warm Twilight Rose

            half3 bandTeal = mix(cMint, cEmerald, half(smoothstep(0.0f, 0.25f, spectrumCoord)));
            half3 bandBlue = mix(cIce, cBlue, half(smoothstep(0.30f, 0.62f, spectrumCoord)));
            half3 bandNebula = mix(cIndigo, cViolet, half(smoothstep(0.62f, 0.92f, spectrumCoord)));

            auroraRGB = mix(bandTeal, bandBlue, half(smoothstep(0.18f, 0.52f, spectrumCoord)));
            auroraRGB = mix(auroraRGB, bandNebula, half(smoothstep(0.52f, 0.86f, spectrumCoord)));

            half roseWeight = half(clamp(roseGlint * (0.45f + silkFilament * 0.55f) * 0.52f
                                        + smoothstep(0.84f, 1.0f, spectrumCoord) * 0.28f, 0.0f, 0.48f));
            auroraRGB = mix(auroraRGB, cRose, roseWeight);

            half3 silkHighlight = half3(0.80h, 0.95h, 1.00h);
            auroraRGB = mix(auroraRGB, silkHighlight, half(clamp(silkFilament * curtain * 0.42f, 0.0f, 0.42f)));
        } else {
            half3 pCeladon  = half3(0.149h, 0.580h, 0.541h);
            half3 pSky      = half3(0.243h, 0.596h, 0.871h);
            half3 pIndigo   = half3(0.365h, 0.460h, 0.863h);
            half3 pRose     = half3(0.855h, 0.485h, 0.635h);

            auroraRGB = mix(pCeladon, pSky, half(smoothstep(0.15f, 0.52f, spectrumCoord)));
            auroraRGB = mix(auroraRGB, pIndigo, half(smoothstep(0.52f, 0.84f, spectrumCoord)));
            half roseWeight = half(clamp(roseGlint * 0.42f + smoothstep(0.82f, 1.0f, spectrumCoord) * 0.24f, 0.0f, 0.40f));
            auroraRGB = mix(auroraRGB, pRose, roseWeight);
            auroraRGB = mix(auroraRGB, half3(0.95h, 0.98h, 1.00h), half(clamp(silkFilament * curtain * 0.30f, 0.0f, 0.30f)));
        }

        float isCoralAlert = step(0.22f, float(accentRGB.r) - float(accentRGB.b));
        auroraRGB = mix(auroraRGB, accentRGB, half(isCoralAlert * 0.78f));

        half outA = half(alpha);
        return half4(clampSafeCosmicSpectrum(auroraRGB) * outA, outA);
    }
}

// MARK: - Free Default `.aurora` Original v0.20 Native MTKView Compute/Render Pipelines

struct HealthFieldUniforms {
    float2 viewportSize;
    float time;
    float health;
    float4 accent;
    float isDark;
    float scanBoost;
    float thermalLoad;
    float padding;
};

struct FullscreenVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenVertexOut healthFieldVertex(uint vertexID [[vertex_id]]) {
    float2 positions[3] = {
        float2(-1.0f, -1.0f),
        float2( 3.0f, -1.0f),
        float2(-1.0f,  3.0f)
    };
    float2 pos = positions[vertexID];
    FullscreenVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.uv = float2(pos.x, -pos.y);
    return out;
}

fragment half4 healthFieldFragment(
    FullscreenVertexOut in [[stage_in]],
    constant HealthFieldUniforms &u [[buffer(0)]]
) {
    half4 aurora = evaluateV20AuroraHealthField(
        in.uv,
        u.time,
        u.health,
        half3(u.accent.rgb),
        u.isDark,
        u.scanBoost
    );
    half3 baseBg = (u.isDark > 0.5f)
        ? half3(0.0235h, 0.0275h, 0.0431h) // #06070B Pure Obsidian
        : half3(0.9725h, 0.9647h, 0.9451h); // #F8F6F1 Warm Porcelain White
    half3 composited = clampSafeCosmicSpectrum(aurora.rgb + baseBg * (1.0h - aurora.a));
    return half4(composited, 1.0h);
}

kernel void healthFieldCompute(
    texture2d<half, access::write> outTex [[texture(0)]],
    constant HealthFieldUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width();
    uint h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) {
        return;
    }
    float2 uv = ((float2(gid) + 0.5f) / float2(float(w), float(h))) * 2.0f - 1.0f;
    half4 aurora = evaluateV20AuroraHealthField(
        uv,
        u.time,
        u.health,
        half3(u.accent.rgb),
        u.isDark,
        u.scanBoost
    );
    half3 baseBg = (u.isDark > 0.5f)
        ? half3(0.0235h, 0.0275h, 0.0431h)
        : half3(0.9725h, 0.9647h, 0.9451h);
    half3 composited = clampSafeCosmicSpectrum(aurora.rgb + baseBg * (1.0h - aurora.a));
    outTex.write(half4(composited, 1.0h), gid);
}

// MARK: - Stitchable SwiftUI Optical Lens (Cosmic-Only)

[[stitchable]] half4 healthField(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float health,
    half4 accent,
    float isDark
) {
    float2 safeSize = max(size, float2(1.0f));
    float2 uv = (position / safeSize) * 2.0f - 1.0f;
    return evaluateV20AuroraHealthField(uv, time, health, accent.rgb, isDark, 0.0f);
}

[[stitchable]] half4 liquidGlassLens(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float cornerRadius,
    float2 lightDir,
    float intensity,
    float isDark
) {
    float2 safeSize = max(size, float2(2.0f));
    float2 halfSize = safeSize * 0.5f;
    float2 p = position - halfSize;
    float clampedR = min(cornerRadius, min(halfSize.x, halfSize.y));
    float d = sdRoundedBox(p, halfSize, clampedR);
    if (d > 0.5f) {
        return layer.sample(position);
    }
    float minDim = min(safeSize.x, safeSize.y);
    float bevelWidth = clamp(minDim * 0.14f, 3.0f, 12.0f);
    float edgeFactor = smoothstep(-bevelWidth, 0.0f, d);
    float parabolicBevel = edgeFactor * edgeFactor;

    float2 q = abs(p) - halfSize + float2(clampedR);
    float2 rawNormal = (max(q.x, q.y) > 0.0f)
        ? normalize(max(q, float2(0.0f)) + float2(1e-4f)) * sign(p)
        : ((q.x > q.y) ? float2(sign(p.x), 0.0f) : float2(0.0f, sign(p.y)));

    float k = clamp(intensity, 0.0f, 1.5f);
    float refractPx = parabolicBevel * 1.15f * k;
    float chromaPx = parabolicBevel * 1.00f * k;

    float2 basePos = clamp(position - rawNormal * refractPx, float2(0.5f), safeSize - float2(0.5f));
    float2 posR = clamp(basePos - rawNormal * chromaPx, float2(0.5f), safeSize - float2(0.5f));
    float2 posB = clamp(basePos + rawNormal * chromaPx, float2(0.5f), safeSize - float2(0.5f));

    half4 sR = layer.sample(posR);
    half4 sG = layer.sample(basePos);
    half4 sB = layer.sample(posB);

    half4 centerSample = layer.sample(position);
    half4 outCol = mix(centerSample, half4(sR.r, sG.g, sB.b, sG.a), half(parabolicBevel * 0.80f));

    float rimMask = smoothstep(-2.0f, -0.3f, d) * (1.0f - smoothstep(-0.2f, 0.5f, d));
    float2 normLight = normalize(lightDir + float2(1e-4f, -1e-4f));
    float specAlign = pow(clamp(dot(rawNormal, normLight) * 0.5f + 0.5f, 0.0f, 1.0f), 2.4f);

    half3 prismRim = mix(half3(0.875h, 0.659h, 0.498h), half3(0.957h, 0.863h, 0.737h), half(specAlign * 0.65f));
    float rimStrength = (isDark > 0.5f ? 0.30f : 0.22f) * k * (0.45f + 0.70f * specAlign);
    half3 lifted = clampSafeCosmicSpectrum(outCol.rgb + prismRim * half(rimMask * rimStrength) * outCol.a);
    return half4(lifted, outCol.a);
}

// Free default `.aurora` Liquid Glass optical lens, restored byte-for-byte from the original Aurora Hypernova
// shader (aeab861): parabolic bezel refraction, 1.0-1.5pt RGB prism rim and the aurora emerald / ice rim.
// `.cosmic` never uses it (no green / purple fringes on warm-obsidian UI) and `.classic` stays Metal-free.
static inline half3 clampSafeAuroraLensSpectrum(half3 rgb) {
    float3 c = clamp(float3(rgb), 0.0f, 1.0f);
    if (c.g <= c.r && c.g <= c.b) {
        float peak = max(c.r, c.b);
        if (peak > 0.12f) {
            float delta = peak - c.g;
            float sat = delta / peak;
            bool inBluePurple = (c.r - c.g) * 3.0f >= (c.b - c.g) * 0.90f;
            bool inRedPurple  = (c.b - c.g) * 6.0f >= (c.r - c.g) * 4.55f;
            if (sat > 0.43f && inBluePurple && inRedPurple) {
                if (c.b >= c.r) {
                    c.g = max(c.g, c.b * 0.58f);
                    c.r = min(c.r, c.g + (c.b - c.g) * 0.26f);
                } else {
                    c.g = max(c.g, c.r * 0.50f);
                    c.b = min(c.b, c.g + (c.r - c.g) * 0.68f);
                }
            }
        }
    }
    return half3(clamp(c, 0.0f, 1.0f));
}

[[stitchable]] half4 liquidGlassLensAurora(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float cornerRadius,
    float2 lightDir,
    float intensity,
    float isDark
) {
    float2 safeSize = max(size, float2(2.0f));
    float2 halfSize = safeSize * 0.5f;
    float2 p = position - halfSize;
    float clampedR = min(cornerRadius, min(halfSize.x, halfSize.y));
    float d = sdRoundedBox(p, halfSize, clampedR);

    if (d > 0.5f) {
        return layer.sample(position);
    }

    float minDim = min(safeSize.x, safeSize.y);
    float bevelWidth = clamp(minDim * 0.16f, 4.0f, 14.0f);
    float edgeFactor = smoothstep(-bevelWidth, 0.0f, d);
    float parabolicBevel = edgeFactor * edgeFactor;

    float2 q = abs(p) - halfSize + float2(clampedR);
    float2 rawNormal = (max(q.x, q.y) > 0.0f)
        ? normalize(max(q, float2(0.0f)) + float2(1e-4f)) * sign(p)
        : ((q.x > q.y) ? float2(sign(p.x), 0.0f) : float2(0.0f, sign(p.y)));

    float k = clamp(intensity, 0.0f, 1.5f);
    float refractPx = parabolicBevel * 1.45f * k;
    float chromaPx = parabolicBevel * 1.25f * k;

    float2 basePos = clamp(position - rawNormal * refractPx, float2(0.5f), safeSize - float2(0.5f));
    float2 posR = clamp(basePos - rawNormal * chromaPx, float2(0.5f), safeSize - float2(0.5f));
    float2 posG = basePos;
    float2 posB = clamp(basePos + rawNormal * chromaPx, float2(0.5f), safeSize - float2(0.5f));

    half4 sR = layer.sample(posR);
    half4 sG = layer.sample(posG);
    half4 sB = layer.sample(posB);

    half4 centerSample = layer.sample(position);
    half4 refracted = half4(sR.r, sG.g, sB.b, sG.a);
    half4 outCol = mix(centerSample, refracted, half(parabolicBevel * 0.85f));

    float rimMask = smoothstep(-2.4f, -0.35f, d) * (1.0f - smoothstep(-0.2f, 0.6f, d));
    float2 normLight = normalize(lightDir + float2(1e-4f, -1e-4f));
    float specAlign = pow(clamp(dot(rawNormal, normLight) * 0.5f + 0.5f, 0.0f, 1.0f), 2.4f);

    float angleCoord = 0.5f + 0.5f * dot(rawNormal, float2(0.7071f, -0.7071f));
    half3 prismRim = mix(
        half3(0.000h, 0.961h, 0.831h),
        half3(0.000h, 0.733h, 0.976h),
        half(smoothstep(0.15f, 0.72f, angleCoord))
    );
    prismRim = mix(prismRim, half3(1.00h, 0.94h, 0.84h), half(specAlign * 0.72f));

    float rimStrength = (isDark > 0.5f ? 0.34f : 0.24f) * k * (0.48f + 0.72f * specAlign);
    half3 lifted = clampSafeAuroraLensSpectrum(outCol.rgb + prismRim * half(rimMask * rimStrength) * outCol.a);
    return half4(lifted, outCol.a);
}

// MARK: - Pro `.cosmic` Cosmic Sovereign — Apple Aerial Zero-Copy Hybrid Plate Composite

struct CosmicAerialUniforms {
    float4 viewport;        // xy = drawable px, zw = 1 / size
    float4 uvTransform;     // xy = focal aspect-fill scale, zw = offset
    float4 parallaxRipple;  // xy = reserved (0, 0), z = ripple progress (0..1), w = ripple active (0/1)
    float4 colorParams;     // x = stageDim, y = exposure, z = timeSeconds, w = sourceMode (0=YCbCr10TV, 1=RGBA, 2=YCbCr10Full)
    float4 bhFocus;         // xy = BH center in viewport UV (0..1 top-down), z = isFrozen, w = isSnapshot
};

struct CosmicAerialOut {
    float4 position [[position]];
    float2 uv;
};

namespace aerial {
    inline float ign(float2 px) {
        return fract(52.9829189f * fract(dot(px, float2(0.06711056f, 0.00583715f))));
    }

    inline float hash21(float2 p) {
        float3 p3 = fract(float3(p.xyx) * 0.1031f);
        p3 += dot(p3, p3.yzx + 33.33f);
        return fract((p3.x + p3.y) * p3.z);
    }

    inline float3 samplePlateSRGB(float2 plateUV,
                                  float sourceMode,
                                  texture2d<float> yTex,
                                  texture2d<float> cbCrTex,
                                  texture2d<float> rgbaTex,
                                  sampler s) {
        float2 uv = clamp(plateUV, float2(0.0f), float2(1.0f));
        if (sourceMode < 0.5f) {
            // 10-bit YCbCr BT.709 Video Range (x420 shifted left 6 bits into r16Unorm / rg16Unorm).
            float yRaw = yTex.sample(s, uv).r;
            float2 cRaw = cbCrTex.sample(s, uv).rg;
            float y = clamp((yRaw - 0.06250095f) * 1.1689319f, 0.0f, 1.0f);
            float cb = (cRaw.x - 0.50000763f) * 1.1428397f;
            float cr = (cRaw.y - 0.50000763f) * 1.1428397f;
            float r = y + 1.5748f * cr;
            float g = y - 0.187324f * cb - 0.468124f * cr;
            float b = y + 1.8556f * cb;
            return clamp(float3(r, g, b), 0.0f, 1.0f);
        } else if (sourceMode > 1.5f) {
            // 10-bit YCbCr BT.709 Full Range.
            float yRaw = yTex.sample(s, uv).r;
            float2 cRaw = cbCrTex.sample(s, uv).rg;
            float y = clamp(yRaw * (65535.0f / 65472.0f), 0.0f, 1.0f);
            float cb = (cRaw.x - 0.50000763f) * (65535.0f / 65472.0f);
            float cr = (cRaw.y - 0.50000763f) * (65535.0f / 65472.0f);
            float r = y + 1.5748f * cr;
            float g = y - 0.187324f * cb - 0.468124f * cr;
            float b = y + 1.8556f * cb;
            return clamp(float3(r, g, b), 0.0f, 1.0f);
        }
        return clamp(rgbaTex.sample(s, uv).rgb, 0.0f, 1.0f);
    }

    // Width-first narrow windows may overscan the plate vertically: the zenith stays OLED black and the
    // foreground dust ridge is mirrored with a gentle darkening (never a smeared clamp row).
    inline float3 samplePlateOverscan(float2 plateUV,
                                      float sourceMode,
                                      texture2d<float> yTex,
                                      texture2d<float> cbCrTex,
                                      texture2d<float> rgbaTex,
                                      sampler s) {
        float2 uv = plateUV;
        float fade = 1.0f;
        if (uv.y > 1.0f) {
            float ex = uv.y - 1.0f;
            uv.y = 1.0f - ex;
            fade *= mix(1.0f, 0.55f, smoothstep(0.0f, 0.10f, ex));
        }
        if (uv.y < 0.0f) {
            fade *= 1.0f - smoothstep(0.0f, 0.02f, -uv.y);
            uv.y = 0.0f;
        }
        float exX = max(-uv.x, uv.x - 1.0f);
        if (exX > 0.0f) {
            fade *= 1.0f - smoothstep(0.0f, 0.03f, exX);
        }
        return samplePlateSRGB(uv, sourceMode, yTex, cbCrTex, rgbaTex, s) * fade;
    }

    // Subtle warm-gold accretion stardust motes flowing around the event horizon during scan/clean interaction.
    inline float3 interactionStardust(float2 uv, float2 focus, float aspect, float t, float strength) {
        if (strength <= 0.001f) return float3(0.0f);
        // Same low-elevation disk-plane ellipse as the scan wavefront (keeps motes off the top capsule / Dock).
        float2 p = (uv - focus) * float2(aspect, 1.0f / 0.45f);
        float r = length(p);
        if (r < 0.14f || r > 0.72f) return float3(0.0f);
        float ang = atan2(p.y, p.x);
        float glow = 0.0f;
        for (int layer = 0; layer < 2; ++layer) {
            float speed = (layer == 0) ? 0.34f : -0.21f;
            float scale = (layer == 0) ? 26.0f : 38.0f;
            float aShift = ang + speed * t / max(r, 0.18f);
            float2 cellUV = float2(r * scale, aShift * (scale * 0.65f));
            float2 cellID = floor(cellUV);
            float2 f = fract(cellUV) - 0.5f;
            float rnd = hash21(cellID + float2(float(layer) * 19.7f, 3.1f));
            if (rnd > 0.962f) {
                float core = exp(-dot(f, f) * 28.0f);
                glow += core * (0.45f + 0.55f * sin(t * 2.4f + rnd * 41.0f));
            }
        }
        float bandMask = smoothstep(0.14f, 0.24f, r) * (1.0f - smoothstep(0.45f, 0.72f, r));
        return float3(0.957f, 0.863f, 0.737f) * (glow * bandMask * strength * 0.38f);
    }
}

vertex CosmicAerialOut cosmicAerialVertex(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1.0f, -1.0f), float2(3.0f, -1.0f), float2(-1.0f, 3.0f) };
    CosmicAerialOut o;
    o.position = float4(pos[vid], 0.0f, 1.0f);
    o.uv = float2(pos[vid].x * 0.5f + 0.5f, 0.5f - pos[vid].y * 0.5f);
    return o;
}

fragment float4 cosmicAerialFragment(CosmicAerialOut in [[stage_in]],
                                     constant CosmicAerialUniforms &U [[buffer(0)]],
                                     texture2d<float> yTex [[texture(0)]],
                                     texture2d<float> cbCrTex [[texture(1)]],
                                     texture2d<float> rgbaTex [[texture(2)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float aspect = U.viewport.x * U.viewport.w;
    float2 viewUV = in.uv;
    float2 focus = U.bhFocus.xy;

    // Focal-aware aspect-fill UV transform (zero cursor parallax shift so pointer motion never sways the stage).
    float2 sampleUV = viewUV * U.uvTransform.xy + U.uvTransform.zw;
    float rippleGold = 0.0f;
    float rippleIvory = 0.0f;
    float dustStrength = 0.0f;
    float rippleMask = 1.0f;
    float umbraMask = 1.0f;

    // Real-time gravitational-lens spacetime ripple: warm-gold outer crest + ivory inner crest (double wavefront).
    if (U.parallaxRipple.w > 0.5f) {
        float progress = clamp(U.parallaxRipple.z, 0.0f, 1.0f);
        // Low-elevation accretion-disk perspective: the gravitational wavefront is an ellipse flattened onto
        // the disk plane (vertical semi-axis = 0.40 x horizontal) and capped at 0.88, so it stays clear of the
        // top capsule and the bottom Dock (max vertical reach +/- 0.35 of the viewport height).
        float2 delta = (viewUV - focus) * float2(aspect, 1.0f / 0.40f);
        float dist = length(delta);
        float waveRadius = 0.08f + progress * 0.80f;
        float r1 = dist - waveRadius;
        float r2 = dist - (waveRadius - 0.042f);
        float life = smoothstep(0.0f, 0.05f, progress) * (1.0f - smoothstep(0.62f, 1.0f, progress));
        float env1 = exp(-(r1 * r1) / 0.00038f) * life;
        float env2 = exp(-(r2 * r2) / 0.00018f) * life;
        // Fade the wavefront strictly out across the event-horizon umbra (centered at focus.y - 0.10)
        // and soften the lower edge over the foreground shelf.
        float2 umbraCenter = focus - float2(0.0f, 0.10f);
        float2 umbraDelta = (viewUV - umbraCenter) * float2(aspect / 0.275f, 1.0f / 0.150f);
        umbraMask = smoothstep(0.95f, 1.32f, length(umbraDelta));
        float lowerAtten = mix(1.0f, 0.72f, smoothstep(0.68f, 0.92f, viewUV.y));
        rippleMask = umbraMask * lowerAtten;
        if (dist > 0.001f && (env1 + env2) > 0.001f) {
            float2 dir = delta / dist;
            // Lensing refraction bends plate UV radially around both expanding crests.
            float warpAmt = -(r1 * env1 + 0.8f * r2 * env2) * 0.040f * umbraMask;
            sampleUV += (dir * float2(1.0f / max(aspect, 0.5f), 0.40f)) * warpAmt;
            rippleGold = env1;
            rippleIvory = env2;
        }
        dustStrength = sin(progress * 3.14159265f);
    }

    float3 srgb = aerial::samplePlateOverscan(sampleUV, U.colorParams.w, yTex, cbCrTex, rgbaTex, s);

    // Subtle filmic dim & warm-ivory interactive wavefront glow (NO brutal 0.850 blue hard cap!).
    float3 lin = pow(max(srgb, float3(0.0f)), float3(2.2f));
    lin *= (U.colorParams.x * U.colorParams.y);

    if (rippleGold + rippleIvory > 0.001f) {
        float plateLuma = dot(srgb, float3(0.2126f, 0.7152f, 0.0722f));
        float plasmaMask = smoothstep(0.025f, 0.14f, plateLuma);
        float3 gold = pow(float3(0.875f, 0.659f, 0.498f), float3(2.2f));     // #DFA87F
        // Inner crest is warm champagne #F4DCBC (no near-neutral ivory, so the inner edge never reads cool grey).
        float3 ivory = pow(float3(0.957f, 0.863f, 0.737f), float3(2.2f));    // #F4DCBC
        lin += (gold * (rippleGold * 0.68f) + ivory * (rippleIvory * 0.52f)) * (rippleMask * plasmaMask);
    }
    if (dustStrength > 0.001f) {
        float3 dust = aerial::interactionStardust(viewUV, focus, aspect, U.colorParams.z, dustStrength) * umbraMask;
        lin += pow(max(dust, float3(0.0f)), float3(2.2f));
    }

    // Smooth filmic soft-shoulder preserving <= 0.5% natural ivory highlights without dead-white washout.
    lin = lin / (1.0f + max(lin - 0.88f, float3(0.0f)) * 0.55f);
    float3 outSRGB = pow(clamp(lin, 0.0f, 1.0f), float3(1.0f / 2.2f));

    // IGN dither +/- 0.5 LSB keeping pure OLED #000000 black space untouched.
    float maxCh = max(outSRGB.r, max(outSRGB.g, outSRGB.b));
    float dither = (aerial::ign(in.position.xy) - 0.5f) * (1.0f / 255.0f) * step(0.005f, maxCh);
    outSRGB = clamp(outSRGB + dither, 0.0f, 1.0f);
    return float4(outSRGB, 1.0f);
}

// Deep-freeze latch: converts the last live 10-bit YCbCr frame into a 1280x800 private BGRA8 texture
// (plate-space, no viewport transform) so the AVAssetReader + decoded pool can be destroyed while frozen.
fragment float4 cosmicAerialLatchFragment(CosmicAerialOut in [[stage_in]],
                                          texture2d<float> yTex [[texture(0)]],
                                          texture2d<float> cbCrTex [[texture(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 srgb = aerial::samplePlateSRGB(in.uv, 0.0f, yTex, cbCrTex, yTex, s);
    return float4(srgb, 1.0f);
}

// Pure-Compute cosmic composite (shares the sole AGX Compute Context with `probe`, avoiding the
// ~265 MiB AGX Render Tiler Context overhead on Apple Silicon).
kernel void cosmicAerialCompute(constant CosmicAerialUniforms &U [[buffer(0)]],
                                texture2d<float> yTex [[texture(0)]],
                                texture2d<float> cbCrTex [[texture(1)]],
                                texture2d<float> rgbaTex [[texture(2)]],
                                texture2d<float, access::write> outTex [[texture(3)]],
                                uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float aspect = U.viewport.x * U.viewport.w;
    float2 viewUV = (float2(gid) + 0.5f) * U.viewport.zw;
    float2 focus = U.bhFocus.xy;

    // Focal-aware aspect-fill UV transform (zero cursor parallax shift so pointer motion never sways the stage).
    float2 sampleUV = viewUV * U.uvTransform.xy + U.uvTransform.zw;
    float rippleGold = 0.0f;
    float rippleIvory = 0.0f;
    float dustStrength = 0.0f;
    float rippleMask = 1.0f;
    float umbraMask = 1.0f;

    // Real-time gravitational-lens spacetime ripple: warm-gold outer crest + ivory inner crest (double wavefront).
    if (U.parallaxRipple.w > 0.5f) {
        float progress = clamp(U.parallaxRipple.z, 0.0f, 1.0f);
        // Low-elevation accretion-disk perspective: the gravitational wavefront is an ellipse flattened onto
        // the disk plane (vertical semi-axis = 0.40 x horizontal) and capped at 0.88, so it stays clear of the
        // top capsule and the bottom Dock (max vertical reach +/- 0.35 of the viewport height).
        float2 delta = (viewUV - focus) * float2(aspect, 1.0f / 0.40f);
        float dist = length(delta);
        float waveRadius = 0.08f + progress * 0.80f;
        float r1 = dist - waveRadius;
        float r2 = dist - (waveRadius - 0.042f);
        float life = smoothstep(0.0f, 0.05f, progress) * (1.0f - smoothstep(0.62f, 1.0f, progress));
        float env1 = exp(-(r1 * r1) / 0.00038f) * life;
        float env2 = exp(-(r2 * r2) / 0.00018f) * life;
        // Fade the wavefront strictly out across the event-horizon umbra (centered at focus.y - 0.10)
        // and soften the lower edge over the foreground shelf.
        float2 umbraCenter = focus - float2(0.0f, 0.10f);
        float2 umbraDelta = (viewUV - umbraCenter) * float2(aspect / 0.275f, 1.0f / 0.150f);
        umbraMask = smoothstep(0.95f, 1.32f, length(umbraDelta));
        float lowerAtten = mix(1.0f, 0.72f, smoothstep(0.68f, 0.92f, viewUV.y));
        rippleMask = umbraMask * lowerAtten;
        if (dist > 0.001f && (env1 + env2) > 0.001f) {
            float2 dir = delta / dist;
            float warpAmt = -(r1 * env1 + 0.8f * r2 * env2) * 0.040f * umbraMask;
            sampleUV += (dir * float2(1.0f / max(aspect, 0.5f), 0.40f)) * warpAmt;
            rippleGold = env1;
            rippleIvory = env2;
        }
        dustStrength = sin(progress * 3.14159265f);
    }

    float3 srgb = aerial::samplePlateOverscan(sampleUV, U.colorParams.w, yTex, cbCrTex, rgbaTex, s);

    float3 lin = pow(max(srgb, float3(0.0f)), float3(2.2f));
    lin *= (U.colorParams.x * U.colorParams.y);

    if (rippleGold + rippleIvory > 0.001f) {
        float plateLuma = dot(srgb, float3(0.2126f, 0.7152f, 0.0722f));
        float plasmaMask = smoothstep(0.025f, 0.14f, plateLuma);
        float3 gold = pow(float3(0.875f, 0.659f, 0.498f), float3(2.2f));     // #DFA87F
        // Inner crest is warm champagne #F4DCBC (no near-neutral ivory, so the inner edge never reads cool grey).
        float3 ivory = pow(float3(0.957f, 0.863f, 0.737f), float3(2.2f));    // #F4DCBC
        lin += (gold * (rippleGold * 0.68f) + ivory * (rippleIvory * 0.52f)) * (rippleMask * plasmaMask);
    }
    if (dustStrength > 0.001f) {
        float3 dust = aerial::interactionStardust(viewUV, focus, aspect, U.colorParams.z, dustStrength) * umbraMask;
        lin += pow(max(dust, float3(0.0f)), float3(2.2f));
    }

    lin = lin / (1.0f + max(lin - 0.88f, float3(0.0f)) * 0.55f);
    float3 outSRGB = pow(clamp(lin, 0.0f, 1.0f), float3(1.0f / 2.2f));

    float maxCh = max(outSRGB.r, max(outSRGB.g, outSRGB.b));
    float dither = (aerial::ign(float2(gid) + 0.5f) - 0.5f) * (1.0f / 255.0f) * step(0.005f, maxCh);
    outSRGB = clamp(outSRGB + dither, 0.0f, 1.0f);
    outTex.write(float4(outSRGB, 1.0f), gid);
}

// Pure-Compute deep-freeze latch (plate-space, no viewport transform).
kernel void cosmicAerialLatchCompute(texture2d<float> yTex [[texture(0)]],
                                     texture2d<float> cbCrTex [[texture(1)]],
                                     texture2d<float, access::write> outTex [[texture(2)]],
                                     uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = (float2(gid) + 0.5f) / float2(outTex.get_width(), outTex.get_height());
    float3 srgb = aerial::samplePlateSRGB(uv, 0.0f, yTex, cbCrTex, yTex, s);
    outTex.write(float4(srgb, 1.0f), gid);
}

// Benchmark / self-check GPU probe: box-downsamples the real CAMetalLayer drawable into 64x40 BGRA8.
kernel void cosmicAerialProbeDownsample(texture2d<float, access::read> src [[texture(0)]],
                                        device uchar4 *dst [[buffer(0)]],
                                        uint2 gid [[thread_position_in_grid]]) {
    const uint outW = 64u;
    const uint outH = 40u;
    if (gid.x >= outW || gid.y >= outH) return;
    uint w = src.get_width();
    uint h = src.get_height();
    uint x0 = gid.x * w / outW;
    uint x1 = max(x0 + 1u, (gid.x + 1u) * w / outW);
    uint y0 = gid.y * h / outH;
    uint y1 = max(y0 + 1u, (gid.y + 1u) * h / outH);
    uint stepX = max(1u, (x1 - x0) / 8u);
    uint stepY = max(1u, (y1 - y0) / 8u);
    float4 acc = float4(0.0f);
    float n = 0.0f;
    for (uint y = y0; y < y1; y += stepY) {
        for (uint x = x0; x < x1; x += stepX) {
            acc += src.read(uint2(x, y));
            n += 1.0f;
        }
    }
    float4 c = clamp(acc / max(n, 1.0f), 0.0f, 1.0f);
    // Drawable is BGRA8Unorm: read() returns RGBA-ordered channels; store as BGRA bytes.
    dst[gid.y * outW + gid.x] = uchar4(uchar(c.b * 255.0f + 0.5f), uchar(c.g * 255.0f + 0.5f), uchar(c.r * 255.0f + 0.5f), 255);
}
