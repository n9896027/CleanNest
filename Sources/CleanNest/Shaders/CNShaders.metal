#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace {
    inline float3 mod289(float3 x) { return x - floor(x * (1.0f / 289.0f)) * 289.0f; }
    inline float2 mod289(float2 x) { return x - floor(x * (1.0f / 289.0f)) * 289.0f; }
    inline float3 permute(float3 x) { return mod289(((x * 34.0f) + 1.0f) * x); }

    // 2D Simplex noise for silky high-latitude night aurora curtains & optical glass refraction.
    float snoise(float2 v) {
        const float4 C = float4(
            0.211324865405187f,   // (3.0 - sqrt(3.0)) / 6.0
            0.366025403784439f,   // 0.5 * (sqrt(3.0) - 1.0)
            -0.577350269189626f,  // -1.0 + 2.0 * C.x
            0.024390243902439f    // 1.0 / 41.0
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

    // Obsidian Night Aurora multi-spectral fluid field (native MTKView & stitchable shared kernel).
    // Dark mode: pure obsidian transparent void (#06070B shows straight through dark pockets, zero gray haze)
    //            illuminated by silky flowing aurora curtains:
    //            Emerald Teal (#2DD4BF / #34D399) -> Ice Blue (#38BDF8 / #60A5FA)
    //            -> Restrained Nebula Indigo/Violet (#818CF8 / #A78BFA) -> Twilight Rose glint (#F472B6).
    // Light mode: warm porcelain mother-of-pearl iridescent glaze (celadon + sky + whisper pearl lavender/rose).
    half4 evaluateHealthField(
        float2 uv,
        float time,
        float health,
        half3 accentRGB,
        float isDark,
        float scanBoost
    ) {
        float radius = length(uv);

        // Smooth circular aperture so aurora fades naturally inside the orbital ring without abrupt edge clipping.
        float outerMask = 1.0f - smoothstep(0.58f, 0.995f, radius);
        if (outerMask <= 0.001f) {
            return half4(0.0h);
        }

        float clampedHealth = clamp(health, 0.0f, 1.0f);
        float boost = clamp(scanBoost, 0.0f, 1.0f);
        float omega = mix(0.24f, 0.11f, clampedHealth) + boost * 0.08f;
        float phase = time * omega;

        // Layer 1: Broad sweeping high-latitude aurora curtain.
        float2 p1 = rotate2d(uv * 0.86f, phase * 0.48f)
                  + float2(cos(phase * 0.72f) * 0.34f, sin(phase * 0.58f) * 0.28f);
        float n1 = snoise(p1);

        // Layer 2: Domain-warped secondary silk ribbon flowing counter-tangentially.
        float2 warp = float2(n1 * 0.46f, -n1 * 0.40f);
        float2 p2 = rotate2d(uv * 1.42f + warp, -phase * 0.42f)
                  + float2(sin(phase * 0.54f) * 0.26f, cos(phase * 0.68f) * 0.26f);
        float n2 = snoise(p2);

        // Layer 3: Delicate optical refraction filaments (ridged silk threads).
        float2 p3 = rotate2d(uv * 2.15f + float2(n2 * 0.38f, n1 * 0.32f), phase * 0.32f)
                  + float2(cos(phase * 0.42f) * 0.20f, -sin(phase * 0.48f) * 0.20f);
        float n3 = snoise(p3);
        float silkFilament = pow(clamp(1.0f - abs(n3), 0.0f, 1.0f), 3.1f);

        // Multi-layer FBM with clean low-cut so unlit obsidian areas remain crystal-clear (zero muddy gray fog).
        float fbm = clamp(0.50f + 0.36f * n1 + 0.25f * n2 + 0.10f * n3, 0.0f, 1.0f);
        float curtain = pow(smoothstep(0.34f, 0.86f, fbm), 1.05f);

        // Two opposing luminous aurora lobes orbiting softly around the center metric.
        float2 emeraldLobePos = float2(cos(phase * 0.76f - 0.5f) * 0.36f, sin(phase * 0.62f - 0.5f) * 0.30f - 0.08f);
        float emeraldLobe = exp(-dot(uv - emeraldLobePos, uv - emeraldLobePos) * 2.45f);

        float2 nebulaLobePos = float2(cos(phase * 0.64f + 2.4f) * 0.38f, sin(phase * 0.72f + 2.4f) * 0.32f + 0.06f);
        float nebulaLobe = exp(-dot(uv - nebulaLobePos, uv - nebulaLobePos) * 2.65f);

        float2 roseGlintPos = float2(cos(-phase * 0.52f + 1.1f) * 0.46f, sin(-phase * 0.58f + 1.1f) * 0.40f);
        float roseGlint = exp(-dot(uv - roseGlintPos, uv - roseGlintPos) * 4.20f);

        // Luminous orbital rim caustic adds depth without obscuring the centered 64pt readout.
        float rimCaustic = smoothstep(0.42f, 0.78f, radius) * (1.0f - smoothstep(0.79f, 0.98f, radius));

        float rawEnergy = curtain * 0.62f
                        + emeraldLobe * 0.44f
                        + nebulaLobe * 0.40f
                        + roseGlint * 0.24f
                        + rimCaustic * (0.20f + curtain * 0.34f)
                        + silkFilament * curtain * 0.30f;

        float clarityEnergy = smoothstep(0.12f, 0.96f, rawEnergy);

        // Calm central readability window so the 64pt hero numeral stays crisp and high-contrast.
        float centerWindow = mix(0.68f, 1.0f, smoothstep(0.06f, 0.54f, radius));
        float healthLum = mix(0.82f, 1.0f, clampedHealth) + boost * 0.12f;
        float peakAlpha = (isDark > 0.5f) ? 0.68f : 0.42f;
        float alpha = clamp(clarityEnergy * outerMask * centerWindow * peakAlpha * healthLum, 0.0f, peakAlpha);

        // Spatial + noise-driven continuous aurora spectrum coordinate in [0, 1].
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
            // Obsidian Night Aurora spectrum:
            // #2DD4BF Emerald Teal -> #38BDF8 Ice Blue -> #60A5FA Sky Aurora -> #818CF8 / #A78BFA Nebula Indigo/Violet -> #F472B6 Twilight Rose
            half3 cEmerald = half3(0.176h, 0.831h, 0.749h); // #2DD4BF
            half3 cMint    = half3(0.204h, 0.827h, 0.600h); // #34D399
            half3 cIce     = half3(0.220h, 0.741h, 0.973h); // #38BDF8
            half3 cBlue    = half3(0.376h, 0.647h, 0.980h); // #60A5FA
            half3 cIndigo  = half3(0.506h, 0.549h, 0.973h); // #818CF8
            half3 cViolet  = half3(0.655h, 0.545h, 0.980h); // #A78BFA
            half3 cRose    = half3(0.957h, 0.447h, 0.714h); // #F472B6

            half3 bandTeal = mix(cMint, cEmerald, half(smoothstep(0.0f, 0.25f, spectrumCoord)));
            half3 bandBlue = mix(cIce, cBlue, half(smoothstep(0.30f, 0.62f, spectrumCoord)));
            half3 bandNebula = mix(cIndigo, cViolet, half(smoothstep(0.62f, 0.92f, spectrumCoord)));

            auroraRGB = mix(bandTeal, bandBlue, half(smoothstep(0.18f, 0.52f, spectrumCoord)));
            auroraRGB = mix(auroraRGB, bandNebula, half(smoothstep(0.52f, 0.86f, spectrumCoord)));

            // Restrained twilight rose refraction only along the upper curtain edge & moving glint lobe.
            half roseWeight = half(clamp(roseGlint * (0.45f + silkFilament * 0.55f) * 0.58f
                                        + smoothstep(0.84f, 1.0f, spectrumCoord) * 0.34f, 0.0f, 0.55f));
            auroraRGB = mix(auroraRGB, cRose, roseWeight);

            // Fine crystalline specular silk thread highlights.
            half3 silkHighlight = half3(0.80h, 0.95h, 1.00h);
            auroraRGB = mix(auroraRGB, silkHighlight, half(clamp(silkFilament * curtain * 0.42f, 0.0f, 0.42f)));
        } else {
            // Warm Porcelain Mother-of-Pearl Iridescent Aurora Glaze:
            // Celadon (#26948A) -> Clear Sky (#3E98DE) -> Soft Pearl Lavender (#8C80DC) -> Warm Pearl Rose (#DE8CB4)
            half3 pCeladon  = half3(0.149h, 0.580h, 0.541h);
            half3 pSky      = half3(0.243h, 0.596h, 0.871h);
            half3 pLavender = half3(0.549h, 0.502h, 0.863h);
            half3 pRose     = half3(0.871h, 0.549h, 0.706h);

            auroraRGB = mix(pCeladon, pSky, half(smoothstep(0.15f, 0.52f, spectrumCoord)));
            auroraRGB = mix(auroraRGB, pLavender, half(smoothstep(0.52f, 0.84f, spectrumCoord)));
            half roseWeight = half(clamp(roseGlint * 0.46f + smoothstep(0.82f, 1.0f, spectrumCoord) * 0.28f, 0.0f, 0.44f));
            auroraRGB = mix(auroraRGB, pRose, roseWeight);
            auroraRGB = mix(auroraRGB, half3(0.95h, 0.98h, 1.00h), half(clamp(silkFilament * curtain * 0.30f, 0.0f, 0.30f)));
        }

        // Smooth critical-pressure shift toward coral red only when system alert explicitly requests danger accent.
        float isCoralAlert = step(0.22f, float(accentRGB.r) - float(accentRGB.b));
        auroraRGB = mix(auroraRGB, accentRGB, half(isCoralAlert * 0.78f));

        half outA = half(alpha);
        return half4(auroraRGB * outA, outA);
    }
}

// MARK: - Native MTKView Fullscreen-Triangle Pipeline (Primary Production Engine)

struct HealthFieldUniforms {
    float2 viewportSize;
    float time;
    float health;
    float4 accent;
    float isDark;
    float scanBoost;
    float2 padding;
};

struct HealthFieldVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex HealthFieldVertexOut healthFieldVertex(uint vertexID [[vertex_id]]) {
    // Vertex-buffer-free fullscreen triangle covering NDC [-1, 1]^2.
    float2 positions[3] = {
        float2(-1.0f, -1.0f),
        float2( 3.0f, -1.0f),
        float2(-1.0f,  3.0f)
    };
    float2 pos = positions[vertexID];
    HealthFieldVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.uv = float2(pos.x, -pos.y);
    return out;
}

fragment half4 healthFieldFragment(
    HealthFieldVertexOut in [[stage_in]],
    constant HealthFieldUniforms &u [[buffer(0)]]
) {
    half4 aurora = evaluateHealthField(
        in.uv,
        u.time,
        u.health,
        half3(u.accent.rgb),
        u.isDark,
        u.scanBoost
    );
    // Composite directly onto pure Obsidian (#06070B) / Warm Porcelain (#F8F6F1) inside the shader
    // so CAMetalLayer stays 100% opaque (enabling WindowServer direct hardware scanout without
    // per-frame full-window NSVisualEffectView re-compositing or +250 MiB backing buffer bloat).
    half3 baseBg = (u.isDark > 0.5f)
        ? half3(0.0235h, 0.0275h, 0.0431h) // #06070B Pure Obsidian
        : half3(0.9725h, 0.9647h, 0.9451h); // #F8F6F1 Warm Porcelain White
    half3 composited = aurora.rgb + baseBg * (1.0h - aurora.a);
    return half4(composited, 1.0h);
}

// Compute kernel entry point sharing the exact same Obsidian Night Aurora evaluator:
// bypasses Apple Silicon TBDR tiler parameter heap & MetalKit CVDisplayLink overhead
// while rendering directly into MTKView's CAMetalLayer drawable texture.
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
    half4 aurora = evaluateHealthField(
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
    half3 composited = aurora.rgb + baseBg * (1.0h - aurora.a);
    outTex.write(half4(composited, 1.0h), gid);
}

// MARK: - Stitchable SwiftUI Compatibility Entry Point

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
    return evaluateHealthField(uv, time, health, accent.rgb, isDark, 0.0f);
}
