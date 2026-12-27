#!/usr/bin/env swift
// CleanNest offline Keplerian accretion-disk reference baking tool (Metal GPU).
//
// NOTE: This standalone offline tool renders procedural RK4 black-hole accretion-disk reference
// sequences for look-development and calibration; it is NOT the single-file generator of the
// bundled breaching-whale cinema plate (`Resources/CosmicPlates/cosmic_gargantua_1600p.mp4`).
//
// Single-stage exact RK4 null geodesics with 3-step self-shadowing scattering, 6-phase linear
// zero-mean seamless loop, and a 96-step 3D sloped foreground obsidian cumulus shelf with backlit rims:
//   1. Balanced shadow dome (camDist=22.0, inclDeg=9.6) keeping a crisp flat horizontal front cut
//      and shadowMask protecting pure #000000.
//   2. High-dynamic champagne / honey-amber / roasted-caramel blackbody ramp with deep AgX shadows.
//   3. Non-periodic turbulent plasma ridges, low emission floor, strong dust extinction, and a tight
//      organic warm photon edge.
//   4. Foreground obsidian cumulus shelf with crisp #DFA87F-#FCDCC2 backlit rims.
//   5. Optional premultiplied EXR cloud enhancement slot.
//
// Usage:
//   swift <tool-path> --preview <outDir> [cloudDir|-] [t ...]
//   swift <tool-path> --full <out.mp4> <stats.json> [cloudDir]

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

struct GargantuaBakeUniforms {
    var outW: UInt32
    var outH: UInt32
    var rowOffset: UInt32
    var rowCount: UInt32
    var samples: UInt32
    var frameIndex: UInt32
    var time: Float
    var loopPeriod: Float
    var centerX: Float
    var centerY: Float
    var camDist: Float
    var tanHalfV: Float
    var inclSin: Float
    var inclCos: Float
    var exposure: Float
    var omega0: Float
    var shutter: Float
    var emission: Float
    var dustScale: Float
    var punch: Float
    var sat: Float
    var midGamma: Float
    var cloudGain: Float
    var ringGain: Float
    var farBack0: Float
    var farBack1: Float
    var silverGain: Float
    var slopeBase: Float
}

private let metalSource = #"""
#include <metal_stdlib>
using namespace metal;

struct GargantuaBakeUniforms {
    uint outW;
    uint outH;
    uint rowOffset;
    uint rowCount;
    uint samples;
    uint frameIndex;
    float time;
    float loopPeriod;
    float centerX;
    float centerY;
    float camDist;
    float tanHalfV;
    float inclSin;
    float inclCos;
    float exposure;
    float omega0;
    float shutter;
    float emission;
    float dustScale;
    float punch;
    float sat;
    float midGamma;
    float cloudGain;
    float ringGain;
    float farBack0;
    float farBack1;
    float silverGain;
    float slopeBase;
};

namespace g {
    constant float kPI = 3.14159265359f;
    constant float kRin = 1.90f;
    constant float kRout = 36.0f;
    constant float kRBound = 40.0f;
    constant float kBCrit = 2.5980762f;   // 3*sqrt(3)/2 (rs = 1)
    constant float kEmitExt = 1.05f;
    constant float kDustExt = 1.75f;

    inline uint hashU(uint x) {
        x ^= x >> 16; x *= 0x7feb352du;
        x ^= x >> 15; x *= 0x846ca68bu;
        x ^= x >> 16;
        return x;
    }
    inline float h3(int3 i) {
        uint h = (uint(i.x) * 0x8da6b343u) ^ (uint(i.y) * 0xd8163841u) ^ (uint(i.z) * 0xcb1ab31fu);
        return float(hashU(h)) * (1.0f / 4294967296.0f);
    }
    inline float hash13(float3 p3) {
        p3 = fract(p3 * 0.1031f);
        p3 += dot(p3, p3.zyx + 31.32f);
        return fract((p3.x + p3.y) * p3.z);
    }
    inline float ign(float2 px) {
        return fract(52.9829189f * fract(dot(px, float2(0.06711056f, 0.00583715f))));
    }
    inline float satf(float x) { return clamp(x, 0.0f, 1.0f); }
    inline float3 srgbToLinear(float3 c) { return pow(max(c, float3(0.0f)), float3(2.2f)); }
    inline float lumaOf(float3 c) { return dot(c, float3(0.2126f, 0.7152f, 0.0722f)); }

    inline float vnoise3(float3 p) {
        float3 fl = floor(p);
        int3 i = int3(fl);
        float3 f = p - fl;
        float3 u = f * f * f * (f * (f * 6.0f - 15.0f) + 10.0f);
        float zv[2];
        for (int z = 0; z < 2; ++z) {
            float a0 = h3(i + int3(0, 0, z));
            float a1 = h3(i + int3(1, 0, z));
            float b0 = h3(i + int3(0, 1, z));
            float b1 = h3(i + int3(1, 1, z));
            zv[z] = mix(mix(a0, a1, u.x), mix(b0, b1, u.x), u.y);
        }
        return mix(zv[0], zv[1], u.z);
    }

    inline float3 octRot(float3 p) {
        return float3(
            0.00f * p.x + 0.80f * p.y + 0.60f * p.z,
           -0.80f * p.x + 0.36f * p.y - 0.48f * p.z,
           -0.60f * p.x - 0.48f * p.y + 0.64f * p.z
        ) * 2.03f;
    }

    inline float fbm3(float3 p, int oct, float gain) {
        float s = 0.0f, a = 0.5f, norm = 0.0f;
        for (int o = 0; o < oct; ++o) {
            s += a * vnoise3(p);
            norm += a;
            p = octRot(p) + float3(11.3f, 7.1f, 5.7f);
            a *= gain;
        }
        return s / max(norm, 1e-4f);
    }

    inline float worleyBillow3(float3 p) {
        float3 fl = floor(p);
        float3 fr = p - fl;
        float dMin = 4.0f;
        for (int z = -1; z <= 1; ++z) {
            for (int y = -1; y <= 1; ++y) {
                for (int x = -1; x <= 1; ++x) {
                    float3 off = float3(float(x), float(y), float(z));
                    float3 cell = fl + off;
                    float3 rnd = float3(hash13(cell + 1.1f), hash13(cell + 17.3f), hash13(cell + 43.7f));
                    float3 d = off + rnd * 0.78f + 0.11f - fr;
                    dMin = min(dMin, dot(d, d));
                }
            }
        }
        return satf(1.0f - sqrt(dMin) * 0.92f);
    }

    inline float3 curlNoise3(float3 p) {
        const float e = 0.095f;
        float3 dx = float3(e, 0.0f, 0.0f);
        float3 dy = float3(0.0f, e, 0.0f);
        float3 dz = float3(0.0f, 0.0f, e);
        float3 oB = float3(31.4f, 17.2f, 53.8f);
        float3 oC = float3(13.9f, 47.6f, 23.1f);
        float pC_dy = vnoise3(p + dy + oC) - vnoise3(p - dy + oC);
        float pB_dz = vnoise3(p + dz + oB) - vnoise3(p - dz + oB);
        float pA_dz = vnoise3(p + dz)      - vnoise3(p - dz);
        float pC_dx = vnoise3(p + dx + oC) - vnoise3(p - dx + oC);
        float pB_dx = vnoise3(p + dx + oB) - vnoise3(p - dx + oB);
        float pA_dy = vnoise3(p + dy)      - vnoise3(p - dy);
        return float3(pC_dy - pB_dz, pA_dz - pC_dx, pB_dx - pA_dy) * (0.5f / e);
    }

    inline float hgPhase(float cosTheta, float g) {
        float g2 = g * g;
        float denom = max(1.0f + g2 - 2.0f * g * cosTheta, 0.02f);
        return (1.0f - g2) / (4.0f * kPI * denom * sqrt(denom));
    }

    inline void cameraBasis(constant GargantuaBakeUniforms &U, thread float3 &camPos, thread float3 &fwd, thread float3 &right, thread float3 &up) {
        camPos = float3(0.0f, U.inclSin, U.inclCos) * U.camDist;
        fwd = -normalize(camPos);
        right = normalize(cross(fwd, float3(0.0f, 1.0f, 0.0f)));
        up = cross(right, fwd);
    }

    inline float3 cameraRay(float2 uv, constant GargantuaBakeUniforms &U) {
        float aspect = float(U.outW) / max(float(U.outH), 1.0f);
        float dx = (uv.x - U.centerX) * 2.0f * U.tanHalfV * aspect;
        float dy = (U.centerY - uv.y) * 2.0f * U.tanHalfV;
        float3 cp, f, r, u;
        cameraBasis(U, cp, f, r, u);
        return normalize(f + r * dx + u * dy);
    }

    inline float diskH(float r) {
        return 0.032f + 0.072f * r / (1.0f + 0.15f * r);
    }
    inline float slabHalf(float r) {
        return 2.4f * diskH(r);
    }

    inline float3 bhGeoAccel(float3 p, float h2) {
        float r2 = dot(p, p);
        float r = sqrt(max(r2, 1e-6f));
        return p * (-1.5f * h2 / max(r2 * r2 * r, 1e-6f));
    }

    // Sparse crisp pinpoint stars outside strong-field deflection.
    inline float3 starField(float3 d, float3 rawDir) {
        if (length(d - rawDir) > 0.16f) return float3(0.0f);
        float3 ad = fabs(rawDir);
        float2 fuv;
        float face;
        if (ad.z >= ad.x && ad.z >= ad.y) {
            face = rawDir.z > 0.0f ? 0.0f : 1.0f;
            fuv = rawDir.xy / max(ad.z, 1e-4f);
        } else if (ad.x >= ad.y) {
            face = rawDir.x > 0.0f ? 2.0f : 3.0f;
            fuv = rawDir.zy / max(ad.x, 1e-4f);
        } else {
            face = rawDir.y > 0.0f ? 4.0f : 5.0f;
            fuv = rawDir.xz / max(ad.y, 1e-4f);
        }
        float2 gg = fuv * 165.0f;
        float2 cell = floor(gg);
        float h = hash13(float3(cell, face * 19.3f + 4.1f));
        if (h < 0.9905f) return float3(0.0f);
        float2 jitter = float2(hash13(float3(cell, face + 41.2f)), hash13(float3(cell, face + 73.8f))) - 0.5f;
        float2 delta = fract(gg) - (0.5f + jitter * 0.55f);
        float core = exp(-dot(delta, delta) * 1150.0f);
        float bright = 0.16f + 0.38f * hash13(float3(cell, face + 97.5f));
        float3 tint = mix(float3(1.0f, 0.94f, 0.86f), float3(0.90f, 0.94f, 1.0f), hash13(float3(cell, face + 123.1f)) * 0.45f);
        return tint * core * bright;
    }

    // Balanced champagne-gold / honey-amber / roasted-caramel blackbody ramp.
    inline float3 cinemaBronzeRamp(float t) {
        const float xs[7] = { 0.00f, 0.16f, 0.36f, 0.56f, 0.76f, 0.94f, 1.25f };
        const float3 cs[7] = {
            float3(  5.0f,   3.0f,   2.0f) / 255.0f,
            float3( 36.0f,  21.0f,  13.0f) / 255.0f,
            float3(108.0f,  72.0f,  42.0f) / 255.0f,
            float3(196.0f, 144.0f,  90.0f) / 255.0f,
            float3(232.0f, 192.0f, 138.0f) / 255.0f,
            float3(247.0f, 226.0f, 194.0f) / 255.0f,
            float3(254.0f, 249.0f, 228.0f) / 255.0f
        };
        float tc = clamp(t, xs[0], xs[6]);
        int i = 0;
        for (int k = 0; k < 6; ++k) { if (tc > xs[k + 1]) i = k + 1; }
        i = min(i, 5);
        float f = (tc - xs[i]) / max(xs[i + 1] - xs[i], 1e-4f);
        return srgbToLinear(mix(cs[i], cs[i + 1], satf(f)));
    }

    inline float diskRadialEnvelope(float rc, float zr, constant GargantuaBakeUniforms &U) {
        float front = smoothstep(-0.22f, 0.52f, zr);
        float wCore = mix(3.45f, 17.5f, front);
        float wHalo = mix(4.60f, 29.0f, front);
        float haloAmp = mix(0.14f, 0.34f, front);
        float dr = max(rc - 2.20f, 0.0f);
        float dualExp = exp(-pow(dr / wCore, 1.48f)) + haloAmp * exp(-dr / wHalo);
        float backCut = mix(1.0f - smoothstep(U.farBack0, U.farBack1, rc), 1.0f, front);
        float outerCut = 1.0f - smoothstep(kRout * 0.74f, kRout, rc);
        // Smooth inner rise right at the photon sphere closes the 12px black moat gap without washing the shadow core.
        float innerRise = smoothstep(1.50f, 2.05f, rc);
        return innerRise * dualExp * backCut * outerCut;
    }

    inline float fastDiskDust(float3 p, constant GargantuaBakeUniforms &U) {
        float rc = length(p.xz);
        if (rc < 1.50f || rc > kRout) return 0.0f;
        float H = diskH(rc);
        float yN = p.y / H;
        if (fabs(yN) > 2.4f) return 0.0f;
        float env = diskRadialEnvelope(rc, p.z / max(rc, 1e-3f), U);
        if (env < 0.002f) return 0.0f;
        float n = fbm3(float3(p.x * 0.42f, yN * 1.4f, p.z * 0.42f), 2, 0.55f);
        return exp(-yN * yN * 1.5f) * env * smoothstep(0.28f, 0.78f, n) * 0.75f;
    }

    struct DiskFields {
        float rhoEmit;
        float rhoDust;
        float temp;
    };

    inline void evalPlasmaLinearPhase(float3 pWarp, float rw, float phi, float lr, float yN,
                                      float dtLoc, int seedIdx, float om,
                                      thread float &zMacro, thread float &zStreak, thread float &zFine, thread float &zDust) {
        float3 seedOff = float3(float(seedIdx) * 19.3f, float(seedIdx) * 11.7f, float(seedIdx) * 29.1f);
        // Radial turbulence break-up disrupts concentric upper-arch banding while preserving waterfall arcs.
        float twist = 1.35f * (fbm3(pWarp * 0.44f + seedOff * 0.30f, 3, 0.54f) - 0.5f);
        float radBreak = 0.30f * (fbm3(pWarp * 0.62f + seedOff * 0.41f + float3(4.1f, 8.3f, 2.7f), 3, 0.55f) - 0.5f);
        float sp = phi + 1.18f * lr + om * dtLoc + twist;
        float lrb = lr + radBreak;
        float ca = cos(sp), sa = sin(sp);

        float3 uMacro  = float3(pWarp.x * 0.44f, yN * 1.10f, pWarp.z * 0.44f) + float3(ca, 0.0f, sa) * 1.25f + seedOff;
        float3 uStreak = float3(ca * 2.15f, sa * 2.15f, lrb * 1.85f) + float3(pWarp.x * 0.26f, yN * 0.85f, pWarp.z * 0.26f) + seedOff * 0.7f;
        float3 uFine   = float3(ca * 4.10f, sa * 4.10f, lrb * 3.65f) + float3(pWarp.x * 0.54f, yN * 1.65f, pWarp.z * 0.54f) + seedOff * 1.3f;

        zMacro  = 0.5f * ((fbm3(uMacro, 3, 0.52f) - 0.5f) + (fbm3(uMacro * 1.31f + float3(17.3f, 5.9f, 29.7f), 3, 0.52f) - 0.5f));
        zStreak = fbm3(uStreak, 6, 0.58f) - 0.5f;
        zFine   = fbm3(uFine, 4, 0.60f) - 0.5f;
        zDust   = fbm3(uStreak * 1.22f + float3(9.1f, 3.4f, 6.2f), 4, 0.55f) - 0.5f;
    }

    inline DiskFields sampleDiskFields(float3 p, float t, constant GargantuaBakeUniforms &U) {
        DiskFields out;
        out.rhoEmit = 0.0f; out.rhoDust = 0.0f; out.temp = 0.0f;
        float rc = length(p.xz);
        if (rc < 1.50f || rc > kRout) return out;
        float H = diskH(rc);
        float zr = p.z / max(rc, 1e-3f);
        float env = diskRadialEnvelope(rc, zr, U);
        if (env < 0.002f) return out;

        float waveP = 2.0f * kPI * fract(t / U.loopPeriod);
        float3 waveDrift = float3(cos(waveP), 0.0f, sin(waveP)) * 0.45f;
        float wave = 0.20f * H * (fbm3(p * 0.20f + waveDrift * 0.65f, 2, 0.52f) - 0.5f);
        float yN = (p.y - wave) / H;
        if (fabs(yN) > 2.4f) return out;

        // Sweet-spot time-advected curl warp breaks concentric sandwich bands while preserving flowing arcs.
        float warpScale = 0.46f + 0.045f * rc;
        float3 pWarp = p + warpScale * curlNoise3(p * 0.26f + waveDrift)
                         + 0.24f * curlNoise3(p * 1.25f + waveDrift * 1.4f + float3(5.3f, 1.9f, 7.1f));
        float rw = max(length(pWarp.xz), 0.85f);
        float phi = atan2(pWarp.z, pWarp.x);
        float lr = log(rw);
        float om = U.omega0 * pow(rw, -1.45f);

        // 6-phase variance-preserving LINEAR zero-mean blend (fluxSwing < 4%, exact 12.0 s loop).
        float segPos = fract(t / U.loopPeriod) * 6.0f;
        int idxA = int(floor(segPos)) % 6;
        int idxB = (idxA + 1) % 6;
        float frac = segPos - floor(segPos);
        float wA = cos(0.5f * kPI * frac);
        float wB = sin(0.5f * kPI * frac);
        float dtA = frac * 2.0f;
        float dtB = (frac - 1.0f) * 2.0f;

        float zmA = 0.0f, zsA = 0.0f, zfA = 0.0f, zdA = 0.0f;
        float zmB = 0.0f, zsB = 0.0f, zfB = 0.0f, zdB = 0.0f;
        if (wA > 0.008f) evalPlasmaLinearPhase(pWarp, rw, phi, lr, yN, dtA, idxA, om, zmA, zsA, zfA, zdA);
        if (wB > 0.008f) evalPlasmaLinearPhase(pWarp, rw, phi, lr, yN, dtB, idxB, om, zmB, zsB, zfB, zdB);

        float zMacro  = (zmA * wA + zmB * wB) * 2.1f;
        float zStreak = (zsA * wA + zsB * wB) * 2.9f;
        float zFine   = (zfA * wA + zfB * wB) * 3.1f;
        float zDust   = (zdA * wA + zdB * wB) * 2.5f;

        float macroMask   = smoothstep(-0.32f, 0.32f, zMacro + 0.10f);
        float streakRidge = pow(satf(1.0f - fabs(zStreak * 2.45f)), 2.55f);
        float fineRidge   = pow(satf(1.0f - fabs(zFine * 2.55f)), 2.15f);
        float dustRidge   = smoothstep(-0.24f, 0.28f, zDust);

        // Restrained warm surge right beneath the shadow stabilizes 6:15 cut without white-hot horseshoe feet.
        float innerSurgeEnv = exp(-pow((rc - 3.05f) / 1.45f, 2.0f)) * smoothstep(-0.05f, 0.50f, zr);
        float frontTurbulence = smoothstep(0.14f, 0.82f, 0.62f * streakRidge + 0.38f * satf(0.58f + zMacro * 1.1f));
        float innerBands = innerSurgeEnv * pow(frontTurbulence, 1.55f) * 0.34f;

        // Lock far-arch baseline energy across the full 12.0 s loop (minimizes t08 dip).
        float archStability = mix(0.82f, 0.34f, smoothstep(-0.10f, 0.42f, zr));
        float frontBoost = mix(1.06f, 1.78f, smoothstep(0.05f, 0.55f, zr));
        float field = 0.56f * streakRidge + 0.30f * fineRidge + 0.14f * macroMask;
        float emitShape = mix(archStability, 1.0f, macroMask) * (0.08f + 1.85f * pow(field, 1.50f)) + innerBands;

        float vertEmit = exp(-yN * yN * mix(2.20f, 1.15f, macroMask));
        float vertDust = exp(-pow(fabs(yN) * 0.95f, 1.50f));
        float outerDust = mix(0.42f, 1.38f, smoothstep(3.2f, 18.0f, rc));

        out.rhoEmit = vertEmit * env * frontBoost * emitShape;
        out.rhoDust = vertDust * env * outerDust * (0.24f + 0.98f * dustRidge * (1.0f - 0.55f * satf(streakRidge)));
        float radialT = pow(clamp(kRin / max(rc, 1.50f), 0.10f, 1.08f), 0.55f);
        float innerHeat = 0.26f * exp(-pow((rc - 2.15f) / 0.72f, 2.0f)) + 0.14f * innerBands;
        out.temp = satf(radialT * (0.48f + 0.68f * field) + innerHeat - 0.14f * dustRidge);
        return out;
    }

    // ---------- 3D sloped foreground obsidian cumulus shelf ----------
    inline void evalCloudLinearPhase(float3 pCam, float z, float dtLoc, int seedIdx,
                                     thread float &zPuff, thread float &zFine) {
        float shift = dtLoc * 0.085f;
        float3 seedOff = float3(float(seedIdx) * 14.3f, float(seedIdx) * 8.1f, float(seedIdx) * 19.7f);
        float3 qc = float3(pCam.x * 0.52f - shift, pCam.y * 0.72f, z * 0.42f - shift * 0.22f) + seedOff;
        float wb = worleyBillow3(qc * 0.80f + float3(3.1f, 7.2f, 1.9f));
        zPuff = (fbm3(qc, 3, 0.56f) - 0.5f) * 0.60f + (wb - 0.52f) * 0.60f;
        zFine = fbm3(qc * 2.45f + float3(zPuff * 1.4f, zPuff * 0.9f, 0.0f), 4, 0.60f) - 0.5f;
    }

    inline float cloudShelfDensity(float3 pCam, float t, constant GargantuaBakeUniforms &U, thread float &heightFrac) {
        float z = -pCam.z;
        if (z < 6.5f || z > 16.5f) { heightFrac = 0.0f; return 0.0f; }
        float zNorm = (z - 6.5f) / 10.0f;
        float aspect = float(U.outW) / max(float(U.outH), 1.0f);
        float halfH = z * U.tanHalfV;
        float halfW = halfH * aspect;
        float u = 0.5f + pCam.x / max(2.0f * halfW, 1e-3f);
        float v = 0.5f - pCam.y / max(2.0f * halfH, 1e-3f);

        float slopeV = U.slopeBase + 0.245f * u - 0.022f * sin(u * 4.8f + 0.25f);
        float depthLayer = (1.0f - zNorm) * 0.088f;
        float targetTopV = slopeV + depthLayer;

        float segPos = fract(t / U.loopPeriod) * 6.0f;
        int idxA = int(floor(segPos)) % 6;
        int idxB = (idxA + 1) % 6;
        float frac = segPos - floor(segPos);
        float wA = cos(0.5f * kPI * frac);
        float wB = sin(0.5f * kPI * frac);
        float dtA = frac * 2.0f;
        float dtB = (frac - 1.0f) * 2.0f;

        float zpA = 0.0f, zfA = 0.0f, zpB = 0.0f, zfB = 0.0f;
        if (wA > 0.01f) evalCloudLinearPhase(pCam, z, dtA, idxA, zpA, zfA);
        if (wB > 0.01f) evalCloudLinearPhase(pCam, z, dtB, idxB, zpB, zfB);

        float zPuff = (zpA * wA + zpB * wB) * 2.15f;
        float zFine = (zfA * wA + zfB * wB) * 2.45f;
        float puffN = satf(0.5f + zPuff * 0.65f);
        float fineN = pow(satf(1.0f - fabs(zFine * 1.95f)), 1.65f);
        float crestV = targetTopV - (puffN - 0.42f) * 0.165f - (fineN - 0.42f) * 0.056f;
        float into = v - crestV;
        if (into < -0.020f) { heightFrac = 0.0f; return 0.0f; }

        heightFrac = satf(1.0f - into / 0.145f);
        // Soft edge + longer zFade remove the mid-lower curved seam and ridge grit.
        float edge = smoothstep(-0.012f, 0.022f, into + (fineN - 0.5f) * 0.010f);
        float zFade = smoothstep(6.5f, 9.6f, z) * smoothstep(16.5f, 13.5f, z);
        float lobe = smoothstep(0.16f, 0.88f, 0.62f * puffN + 0.38f * fineN);
        return edge * zFade * mix(0.30f, 2.15f, lobe) * U.dustScale;
    }
}

using namespace g;

kernel void shadeDisk(texture2d<float, access::write> outHDR [[texture(0)]],
                      constant GargantuaBakeUniforms &U [[buffer(0)]],
                      uint2 gid [[thread_position_in_grid]]) {
    uint ox = gid.x;
    uint oy = gid.y + U.rowOffset;
    if (ox >= U.outW || oy >= U.outH || gid.y >= U.rowCount) return;

    float3 cp, fwd, rgt, upv;
    cameraBasis(U, cp, fwd, rgt, upv);
    const float3 coreTint = srgbToLinear(float3(244.0f, 212.0f, 170.0f) / 255.0f);
    const float3 ambientDustCol = srgbToLinear(float3(14.0f, 9.0f, 6.0f) / 255.0f);
    const float2 ssOff[4] = {
        float2(-0.375f, -0.125f), float2(0.125f, -0.375f),
        float2( 0.375f,  0.125f), float2(-0.125f,  0.375f)
    };
    uint nSamp = max(U.samples, 1u);
    float3 acc = float3(0.0f);
    float maskAcc = 0.0f;
    float2 resF = float2(float(U.outW), float(U.outH));

    for (uint s = 0; s < nSamp; ++s) {
        float2 uv = (float2(float(ox), float(oy)) + 0.5f + ssOff[s & 3u]) / resF;
        float t = U.time + ((float(s) + 0.5f) / float(nSamp) - 0.5f) * U.shutter;
        float jitter = ign(float2(float(ox), float(oy)) + float(s) * 19.7f);
        float3 rd = cameraRay(uv, U);

        float3 p = cp;
        float3 v = rd;
        float3 hVec = cross(p, v);
        float h2 = dot(hVec, hVec);
        bool captured = false;
        float Tr = 1.0f;
        float3 L = float3(0.0f);

        // Subtle organic warm photon edge strictly above the horizon cut (eliminates double chrome ring & lower ghost arc).
        float bImp = sqrt(h2);
        float dB = bImp - kBCrit;
        float ringBoost = 0.0f;
        float3 ringCol = float3(0.0f);
        float upperOnly = smoothstep(U.centerY + 0.035f, U.centerY - 0.025f, uv.y);
        if (upperOnly > 0.01f && dB >= -0.004f && dB <= 0.024f) {
            float ang = atan2(uv.y - U.centerY, uv.x - U.centerX);
            float waveP = 2.0f * kPI * fract(t / U.loopPeriod);
            float turb = 0.55f + 0.70f * fbm3(float3(cos(ang) * 4.6f, sin(ang) * 4.6f, sin(waveP) * 0.5f + cos(waveP) * 0.5f), 2, 0.55f);
            float sideT = 0.5f - 0.5f * clamp((uv.x - U.centerX) / 0.16f, -1.0f, 1.0f);
            float softEdge = exp(-pow((dB - 0.0042f) / 0.0055f, 2.0f));
            ringBoost = upperOnly * softEdge * turb * mix(0.55f, 1.05f, sideT) * U.ringGain;
            ringCol = cinemaBronzeRamp(mix(0.80f, 1.00f, sideT));
        }

        int crossings = 0;
        float prevY = p.y;
        for (int i = 0; i < 720; ++i) {
            float r = length(p);
            if (r <= 1.005f) { captured = true; break; }
            if (i > 4 && r > kRBound && dot(p, v) > 0.0f) break;

            float ds = clamp(0.095f * (r - 0.90f), 0.010f, 1.35f);
            if (r < 3.8f) {
                ds = min(ds, clamp(0.011f + 0.019f * max(r - 1.4f, 0.0f), 0.010f, 0.052f));
            }
            float rc = length(p.xz);
            bool inside = (rc > 1.50f && rc < kRout && fabs(p.y) < slabHalf(rc));
            if (inside) {
                ds = min(ds, max(0.14f * diskH(rc), 0.012f));
            }
            float dt = ds / max(length(v), 1.0f);

            // Firmly extinguish secondary ghost arc passing underneath the foreground horizon cut.
            if (crossings >= 1 && p.y < -0.22f && p.z < 0.0f && rc < kRout) {
                Tr *= exp(-0.92f * ds);
                if (Tr < 0.008f) { Tr = 0.0f; break; }
            }

            if (inside) {
                float stratJ = (float(s) + jitter) / float(nSamp) - 0.5f;
                float3 pSample = p + v * (dt * stratJ * 0.85f);
                DiskFields f = sampleDiskFields(pSample, t, U);
                float sigmaT = kEmitExt * f.rhoEmit + kDustExt * f.rhoDust;
                if (sigmaT > 1e-4f) {
                    float stepT = exp(-sigmaT * ds);
                    float3 vDir = normalize(v);
                    float beta = min(0.58f * sqrt(1.0f / (2.0f * max(rc - 1.0f, 0.22f))), 0.64f);
                    float3 vhat = normalize(float3(pSample.z, 0.0f, -pSample.x));
                    float cosTV = dot(vhat, -vDir);
                    float gamma = rsqrt(1.0f - beta * beta);
                    float D = 1.0f / (gamma * (1.0f - beta * cosTV));
                    float dopplerBoost = clamp(pow(D, 0.42f), 0.89f, 1.15f);
                    float grav = sqrt(max(1.0f - 0.82f / max(rc, 1.85f), 0.16f));

                    float3 lDir = normalize(float3(-pSample.x, 0.35f * (pSample.y >= 0.0f ? 1.0f : -1.0f), -pSample.z));
                    float tauLight = (
                        fastDiskDust(pSample + lDir * 0.45f, U) * 0.55f +
                        fastDiskDust(pSample + lDir * 1.15f, U) * 0.32f +
                        fastDiskDust(pSample + lDir * 2.25f, U) * 0.13f
                    ) * 2.0f;
                    float powder = 1.0f - 0.72f * exp(-2.2f * tauLight);
                    float phase = mix(hgPhase(dot(lDir, -vDir), 0.70f), hgPhase(dot(lDir, -vDir), -0.22f), 0.25f);
                    float scatterAtten = exp(-tauLight) * powder * clamp(phase * 0.75f, 0.14f, 1.65f);

                    float tempObs = clamp(f.temp * clamp(pow(D * grav, 0.24f), 0.90f, 1.15f), 0.03f, 1.24f);
                    float3 emitCol = cinemaBronzeRamp(tempObs) * (U.emission * f.rhoEmit * dopplerBoost * (0.42f + 1.65f * f.temp * f.temp));
                    float3 dustScatter = coreTint * scatterAtten * f.rhoDust * 0.72f;
                    float3 dustAmb = ambientDustCol * f.rhoDust * 0.24f;

                    float3 stepRad = emitCol + dustScatter + dustAmb;
                    L += Tr * (stepRad / max(sigmaT, 1e-4f)) * (1.0f - stepT);
                    Tr *= stepT;
                    if (Tr < 0.008f) { Tr = 0.0f; break; }
                }
            }

            float3 a1 = bhGeoAccel(p, h2);
            float3 p2 = p + v * (0.5f * dt);
            float3 v2 = v + a1 * (0.5f * dt);
            float3 a2 = bhGeoAccel(p2, h2);
            float3 p3 = p + v2 * (0.5f * dt);
            float3 v3 = v + a2 * (0.5f * dt);
            float3 a3 = bhGeoAccel(p3, h2);
            float3 p4 = p + v3 * dt;
            float3 v4 = v + a3 * dt;
            float3 a4 = bhGeoAccel(p4, h2);
            p += (v + 2.0f * v2 + 2.0f * v3 + v4) * (dt / 6.0f);
            v += (a1 + 2.0f * a2 + 2.0f * a3 + a4) * (dt / 6.0f);
            if ((prevY >= 0.0f && p.y < 0.0f) || (prevY < 0.0f && p.y >= 0.0f)) {
                crossings += 1;
            }
            prevY = p.y;
        }

        if (!captured && ringBoost > 0.001f && Tr > 0.01f) {
            L += ringCol * ringBoost * Tr;
        }
        if (!captured && Tr > 0.01f) {
            L += starField(normalize(v), rd) * Tr;
        }
        float shadowMask = (captured && Tr > 0.45f) ? satf((Tr - 0.45f) / 0.45f) : 0.0f;
        acc += L;
        maskAcc += shadowMask;
    }
    outHDR.write(float4(acc / float(nSamp), maskAcc / float(nSamp)), uint2(ox, oy));
}

kernel void shadeDust(texture2d<float, access::write> outDust [[texture(0)]],
                      texture2d<float, access::write> outSilver [[texture(1)]],
                      constant GargantuaBakeUniforms &U [[buffer(0)]],
                      uint2 gid [[thread_position_in_grid]]) {
    uint ox = gid.x;
    uint oy = gid.y + U.rowOffset;
    if (ox >= U.outW || oy >= U.outH || gid.y >= U.rowCount) return;
    float2 uvBase = (float2(float(ox), float(oy)) + 0.5f) / float2(float(U.outW), float(U.outH));
    if (uvBase.y < 0.58f) {
        outDust.write(float4(0.0f, 0.0f, 0.0f, 1.0f), uint2(ox, oy));
        outSilver.write(float4(0.0f, 0.0f, 0.0f, 0.0f), uint2(ox, oy));
        return;
    }

    float aspect = float(U.outW) / max(float(U.outH), 1.0f);
    float3 lightDir = normalize(float3(-0.14f, 0.68f, -0.72f));
    const float3 colValley = srgbToLinear(float3( 5.0f,  4.0f,  3.0f) / 255.0f);
    const float3 colMid    = srgbToLinear(float3(15.0f, 10.0f,  6.0f) / 255.0f);
    const float3 colWarm   = srgbToLinear(float3(40.0f, 24.0f, 13.0f) / 255.0f);
    const float3 colSilver = srgbToLinear(mix(float3(232.0f, 166.0f, 108.0f), float3(246.0f, 206.0f, 152.0f), 0.25f) / 255.0f);
    const float2 ssOff[4] = {
        float2(-0.25f, -0.25f), float2(0.25f, -0.25f),
        float2(-0.25f,  0.25f), float2(0.25f,  0.25f)
    };
    const int N = 96;
    const float tMin = 6.5f;
    const float tMax = 16.5f;
    float dt = (tMax - tMin) / float(N);
    float2 resF = float2(float(U.outW), float(U.outH));

    float3 LbodyAcc = float3(0.0f);
    float3 LsilverAcc = float3(0.0f);
    float TrAcc = 0.0f;
    float ignBase = ign(float2(float(ox), float(oy)));
    for (int s = 0; s < 4; ++s) {
        float2 uv = uvBase + ssOff[s] / resF;
        float dx = (uv.x - U.centerX) * 2.0f * U.tanHalfV * aspect;
        float dy = (U.centerY - uv.y) * 2.0f * U.tanHalfV;
        float3 rdCam = normalize(float3(dx, dy, -1.0f));
        float phase = mix(hgPhase(dot(rdCam, lightDir), 0.76f), hgPhase(dot(rdCam, lightDir), -0.22f), 0.20f);
        // Low-discrepancy IGN blue-noise jitter smooths grit on backlit cloud crests.
        float jitter = fract(ignBase + float(s) * 0.61803399f);

        float Tr = 1.0f;
        float3 Lbody = float3(0.0f);
        float3 Lsilver = float3(0.0f);
        for (int i = 0; i < N; ++i) {
            float tt = tMin + (float(i) + jitter) * dt;
            float3 pCam = rdCam * tt;
            float hFrac = 0.0f;
            float dens = cloudShelfDensity(pCam, U.time, U, hFrac);
            if (dens < 0.002f) continue;

            float hTmp = 0.0f;
            float tauLight = (
                cloudShelfDensity(pCam + lightDir * 0.35f, U.time, U, hTmp) * 0.42f +
                cloudShelfDensity(pCam + lightDir * 0.90f, U.time, U, hTmp) * 0.30f +
                cloudShelfDensity(pCam + lightDir * 1.80f, U.time, U, hTmp) * 0.18f +
                cloudShelfDensity(pCam + lightDir * 3.00f, U.time, U, hTmp) * 0.10f
            ) * 2.6f;

            float powder = 1.0f - 0.86f * exp(-2.8f * tauLight);
            float directLit = exp(-tauLight) * powder;
            // Warm #DFA87F transmitted rim along the outermost 2-5% cloud ridge crests.
            float thinCrown = exp(-tauLight * 0.64f) * (1.0f - exp(-3.4f * tauLight)) * pow(hFrac, 4.4f);

            float3 body = mix(colValley, mix(colMid, colWarm, satf(directLit * 0.82f)),
                              satf(pow(hFrac, 2.20f) * 0.20f + directLit * 0.54f));
            float3 silver = colSilver * thinCrown * clamp(phase * 1.55f, 0.28f, 3.6f) * (11.5f + 4.8f * pow(directLit, 1.5f)) * U.silverGain;

            float alpha = 1.0f - exp(-dens * dt * 0.85f);
            Lbody += Tr * body * alpha;
            Lsilver += Tr * silver * alpha;
            Tr *= (1.0f - alpha);
            if (Tr < 0.006f) { Tr = 0.0f; break; }
        }
        LbodyAcc += Lbody;
        LsilverAcc += Lsilver;
        TrAcc += Tr;
    }
    outDust.write(float4(LbodyAcc * 0.25f, TrAcc * 0.25f), uint2(ox, oy));
    outSilver.write(float4(LsilverAcc * 0.25f, 1.0f), uint2(ox, oy));
}

kernel void bakeBloomDown(texture2d<float> src [[texture(0)]],
                          texture2d<float, access::write> dst [[texture(1)]],
                          constant float &threshold [[buffer(0)]],
                          uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 inv = 1.0f / float2(dst.get_width(), dst.get_height());
    float2 uv = (float2(gid) + 0.5f) * inv;
    float2 o = inv * 0.5f;
    float3 c = src.sample(s, uv).rgb * 0.5f;
    c += src.sample(s, uv + float2(-o.x, -o.y)).rgb * 0.125f;
    c += src.sample(s, uv + float2( o.x, -o.y)).rgb * 0.125f;
    c += src.sample(s, uv + float2(-o.x,  o.y)).rgb * 0.125f;
    c += src.sample(s, uv + float2( o.x,  o.y)).rgb * 0.125f;
    if (threshold > 0.0f) {
        float l = max(c.r, max(c.g, c.b));
        float knee = threshold * 0.5f;
        float soft = clamp(l - threshold + knee, 0.0f, 2.0f * knee);
        soft = soft * soft / (4.0f * knee + 1e-4f);
        float w = max(soft, l - threshold) / max(l, 1e-4f);
        c *= w;
    }
    dst.write(float4(c, 1.0f), gid);
}

kernel void bakeBloomUp(texture2d<float> low [[texture(0)]],
                        texture2d<float> high [[texture(1)]],
                        texture2d<float, access::write> dst [[texture(2)]],
                        uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 inv = 1.0f / float2(dst.get_width(), dst.get_height());
    float2 uv = (float2(gid) + 0.5f) * inv;
    float3 c = float3(0.0f);
    c += low.sample(s, uv + inv * float2(-1, -1)).rgb;
    c += low.sample(s, uv + inv * float2( 1, -1)).rgb;
    c += low.sample(s, uv + inv * float2(-1,  1)).rgb;
    c += low.sample(s, uv + inv * float2( 1,  1)).rgb;
    c += low.sample(s, uv).rgb * 4.0f;
    c += low.sample(s, uv + inv * float2( 0, -1)).rgb * 2.0f;
    c += low.sample(s, uv + inv * float2( 0,  1)).rgb * 2.0f;
    c += low.sample(s, uv + inv * float2(-1,  0)).rgb * 2.0f;
    c += low.sample(s, uv + inv * float2( 1,  0)).rgb * 2.0f;
    c /= 16.0f;
    dst.write(float4(high.read(gid).rgb + c, 1.0f), gid);
}

inline float3 agxInset(float3 v) {
    return float3(
        dot(float3(0.84247906f, 0.07843360f, 0.07922375f), v),
        dot(float3(0.04232824f, 0.87846864f, 0.07916613f), v),
        dot(float3(0.04237565f, 0.07843360f, 0.87914297f), v)
    );
}
inline float3 agxOutset(float3 v) {
    return float3(
        dot(float3( 1.19687901f, -0.09802088f, -0.09902974f), v),
        dot(float3(-0.05289685f,  1.15190313f, -0.09896118f), v),
        dot(float3(-0.05297164f, -0.09804345f,  1.15107367f), v)
    );
}
inline float3 agxContrastApprox(float3 x) {
    float3 x2 = x * x;
    float3 x4 = x2 * x2;
    return 15.5f * x4 * x2 - 40.14f * x4 * x + 31.96f * x4 - 6.868f * x2 * x + 0.4298f * x2 + 0.1191f * x - 0.00232f;
}
inline float3 agxToneMapSRGB(float3 lin, float punch, float satVal) {
    const float minEV = -12.47393f;
    const float maxEV = 4.026069f;
    float3 v = agxInset(max(lin, float3(0.0f)));
    v = clamp((log2(max(v, float3(1e-10f))) - minEV) / (maxEV - minEV), 0.0f, 1.0f);
    v = agxContrastApprox(v);
    float luma = lumaOf(v);
    v = pow(max(v, float3(0.0f)), float3(punch));
    v = luma + satVal * (v - luma);
    v = agxOutset(max(v, float3(0.0f)));
    return clamp(v, 0.0f, 1.0f);
}

kernel void bakeComposite(texture2d<float> hdr [[texture(0)]],
                          texture2d<float> bloom [[texture(1)]],
                          texture2d<float> dust [[texture(2)]],
                          texture2d<float> silverTex [[texture(3)]],
                          texture2d<float> extCloud [[texture(4)]],
                          texture2d<float, access::write> outRGBA [[texture(5)]],
                          constant GargantuaBakeUniforms &U [[buffer(0)]],
                          uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= U.outW || gid.y >= U.outH) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 inv = 1.0f / float2(float(U.outW), float(U.outH));
    float2 uv = (float2(gid) + 0.5f) * inv;
    float4 hdrPx = hdr.read(gid);
    float shadowProtect = 1.0f - smoothstep(0.15f, 0.85f, hdrPx.a) * 0.96f;
    float3 bloomC = bloom.sample(s, uv).rgb;
    float3 bh = hdrPx.rgb + bloomC * 0.011f * shadowProtect;

    float4 d = dust.read(gid);
    float3 silv = silverTex.read(gid).rgb;
    float Td = d.a;
    float3 aboveDisk = bloom.sample(s, uv - float2(0.0f, 0.030f)).rgb * 0.5f + bloom.sample(s, uv - float2(0.0f, 0.070f)).rgb * 0.5f;
    float aboveBoost = clamp(0.65f + lumaOf(aboveDisk) * 0.48f, 0.55f, 2.20f);
    float3 lin = bh * Td + d.rgb + silv * aboveBoost;

    // Optional premultiplied Blender Cycles EXR enhancement pass (active only when cloudGain > 0).
    if (U.cloudGain > 0.001f) {
        float4 cl = extCloud.sample(s, uv);
        float a = clamp(cl.a * U.cloudGain, 0.0f, 1.0f);
        lin = lin * (1.0f - a) + max(cl.rgb, float3(0.0f)) * U.cloudGain;
    }

    float3 srgb = agxToneMapSRGB(lin * U.exposure, U.punch, U.sat);
    // Deep shadow compression clears khaki haze while keeping white-gold highlights luminous.
    float l = lumaOf(srgb);
    float lMapped = (l < 0.42f) ? 0.42f * pow(max(l, 0.0f) / 0.42f, U.midGamma) : l;
    srgb *= (l > 1e-5f) ? lMapped / l : 1.0f;

    float maxCh = max(srgb.r, max(srgb.g, srgb.b));
    float dither = (ign(float2(gid)) - 0.5f) * (1.0f / 1024.0f) * step(0.004f, maxCh);
    srgb = clamp(srgb + dither, 0.0f, 1.0f);
    outRGBA.write(float4(srgb, 1.0f), gid);
}
"""#

final class GargantuaReferenceRenderer {
    let width = 2560
    let height = 1600
    let fps: Int
    let loopPeriod: Float = 12.0
    let samples: Int
    var totalFrames: Int { Int(loopPeriod * Float(fps)) }

    let centerX: Float
    let centerY: Float
    let camDist: Float
    let inclDeg: Float
    let tanHalfV: Float
    let exposure: Float
    let omega0: Float
    let emission: Float
    let dustScale: Float
    let punch: Float
    let sat: Float
    let midGamma: Float
    let cloudGain: Float
    let ringGain: Float
    let farBack0: Float
    let farBack1: Float
    let silverGain: Float
    let slopeBase: Float

    let device: MTLDevice
    let queue: MTLCommandQueue
    let shadePSO: MTLComputePipelineState
    let dustPSO: MTLComputePipelineState
    let downPSO: MTLComputePipelineState
    let upPSO: MTLComputePipelineState
    let compPSO: MTLComputePipelineState

    let hdrTex: MTLTexture
    let dustTex: MTLTexture
    let silverTex: MTLTexture
    let bloomDown: [MTLTexture]
    let bloomUp: [MTLTexture]
    let outTex: MTLTexture
    let cloudTex: MTLTexture
    let emptyCloud: MTLTexture

    init() throws {
        let e = ProcessInfo.processInfo.environment
        func f(_ k: String, _ d: Float) -> Float { Float(e[k] ?? "") ?? d }
        fps = Int(e["CN_GARGANTUA_FPS"] ?? "30") ?? 30
        samples = max(1, min(8, Int(e["CN_GARGANTUA_SPP"] ?? "4") ?? 4))
        centerX = f("CN_GARGANTUA_CX", 0.500)
        centerY = f("CN_GARGANTUA_CY", 0.515)
        camDist = f("CN_GARGANTUA_DIST", 22.0)
        inclDeg = f("CN_GARGANTUA_ELEV", 9.6)
        tanHalfV = f("CN_GARGANTUA_TANV", 0.258)
        exposure = f("CN_GARGANTUA_EXPO", 0.96)
        omega0 = f("CN_GARGANTUA_OMEGA", 1.45)
        emission = f("CN_GARGANTUA_EMIT", 7.8)
        dustScale = f("CN_GARGANTUA_DUSTSCALE", 1.0)
        punch = f("CN_GARGANTUA_PUNCH", 1.08)
        sat = f("CN_GARGANTUA_SAT", 0.98)
        midGamma = f("CN_GARGANTUA_MIDGAMMA", 1.24)
        cloudGain = f("CN_GARGANTUA_CLOUDGAIN", 0.0)
        ringGain = f("CN_GARGANTUA_RING", 0.18)
        farBack0 = f("CN_GARGANTUA_FAR0", 5.2)
        farBack1 = f("CN_GARGANTUA_FAR1", 9.6)
        silverGain = f("CN_GARGANTUA_SILVER", 0.62)
        slopeBase = f("CN_GARGANTUA_SLOPEBASE", 0.745)

        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else {
            throw NSError(domain: "GargantuaRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Metal device"])
        }
        device = dev; queue = q
        let opts = MTLCompileOptions()
        if #available(macOS 15.0, *) { opts.mathMode = .fast } else { opts.fastMathEnabled = true }
        let lib = try dev.makeLibrary(source: metalSource, options: opts)
        func pso(_ n: String) throws -> MTLComputePipelineState { try dev.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
        shadePSO = try pso("shadeDisk"); dustPSO = try pso("shadeDust")
        downPSO = try pso("bakeBloomDown"); upPSO = try pso("bakeBloomUp"); compPSO = try pso("bakeComposite")

        func tex(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int, shared: Bool = false) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = shared ? .shared : .private
            return dev.makeTexture(descriptor: d)!
        }
        hdrTex = tex(.rgba32Float, width, height)
        dustTex = tex(.rgba16Float, width, height)
        silverTex = tex(.rgba16Float, width, height)
        outTex = tex(.rgba16Unorm, width, height, shared: true)
        cloudTex = tex(.rgba16Float, width, height, shared: true)
        emptyCloud = tex(.rgba16Float, 1, 1, shared: true)
        var zero = [UInt16](repeating: 0, count: 4)
        emptyCloud.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 8)
        var downs: [MTLTexture] = [], ups: [MTLTexture] = []
        var bw = width / 2, bh = height / 2
        for level in 0..<5 {
            downs.append(tex(.rgba16Float, bw, bh))
            if level < 4 { ups.append(tex(.rgba16Float, bw, bh)) }
            bw = max(1, bw / 2); bh = max(1, bh / 2)
        }
        bloomDown = downs; bloomUp = ups
    }

    func uniforms(time: Float, frameIndex: Int = 0, rowOffset: Int = 0, rowCount: Int = 0, useCloud: Bool = false) -> GargantuaBakeUniforms {
        let incl = inclDeg * Float.pi / 180.0
        return GargantuaBakeUniforms(
            outW: UInt32(width), outH: UInt32(height),
            rowOffset: UInt32(rowOffset), rowCount: UInt32(rowCount), samples: UInt32(samples),
            frameIndex: UInt32(frameIndex), time: time, loopPeriod: loopPeriod,
            centerX: centerX, centerY: centerY, camDist: camDist, tanHalfV: tanHalfV,
            inclSin: Foundation.sin(incl), inclCos: Foundation.cos(incl), exposure: exposure,
            omega0: omega0, shutter: 0.5 / Float(fps), emission: emission, dustScale: dustScale,
            punch: punch, sat: sat, midGamma: midGamma, cloudGain: useCloud ? cloudGain : 0.0,
            ringGain: ringGain, farBack0: farBack0, farBack1: farBack1, silverGain: silverGain, slopeBase: slopeBase
        )
    }

    private func dispatch(_ enc: MTLComputeCommandEncoder, _ pso: MTLComputePipelineState, w: Int, h: Int) {
        enc.setComputePipelineState(pso)
        enc.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    }

    private func decodeCloud(_ url: URL) -> [Float]? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = width, h = height
        var buf = [Float](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let ok: Bool = buf.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? buf : nil
    }

    func loadCloudBlend(_ items: [(URL, Float)]) -> Bool {
        guard !items.isEmpty else { return false }
        let w = width, h = height
        var acc = [Float](repeating: 0, count: w * h * 4)
        var any = false
        for (url, wt) in items {
            guard let b = decodeCloud(url) else { continue }
            any = true
            for i in 0..<(w * h * 4) { acc[i] += b[i] * wt }
        }
        guard any else { return false }
        var half = [Float16](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h * 4) { half[i] = Float16(acc[i]) }
        cloudTex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: &half, bytesPerRow: w * 8)
        return true
    }

    func renderFrame(time: Float, frameIndex: Int, cloud: Bool) -> [UInt16] {
        let strip = 100
        var row = 0
        while row < height {
            let rc = min(strip, height - row)
            var u = uniforms(time: time, frameIndex: frameIndex, rowOffset: row, rowCount: rc, useCloud: cloud)
            let cb = queue.makeCommandBuffer()!
            let enc = cb.makeComputeCommandEncoder()!
            enc.setTexture(hdrTex, index: 0)
            enc.setBytes(&u, length: MemoryLayout<GargantuaBakeUniforms>.stride, index: 0)
            dispatch(enc, shadePSO, w: width, h: rc)
            enc.setTexture(dustTex, index: 0)
            enc.setTexture(silverTex, index: 1)
            enc.setBytes(&u, length: MemoryLayout<GargantuaBakeUniforms>.stride, index: 0)
            dispatch(enc, dustPSO, w: width, h: rc)
            enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            if let err = cb.error { fputs("shade error: \(err)\n", stderr) }
            row += rc
        }

        var u = uniforms(time: time, frameIndex: frameIndex, useCloud: cloud)
        let cb = queue.makeCommandBuffer()!
        let enc = cb.makeComputeCommandEncoder()!
        var threshold: Float = 1.6, zero: Float = 0.0
        for i in 0..<5 {
            enc.setTexture(i == 0 ? hdrTex : bloomDown[i - 1], index: 0)
            enc.setTexture(bloomDown[i], index: 1)
            if i == 0 { enc.setBytes(&threshold, length: 4, index: 0) } else { enc.setBytes(&zero, length: 4, index: 0) }
            dispatch(enc, downPSO, w: bloomDown[i].width, h: bloomDown[i].height)
        }
        var low = bloomDown[4]
        for i in stride(from: 3, through: 0, by: -1) {
            enc.setTexture(low, index: 0); enc.setTexture(bloomDown[i], index: 1); enc.setTexture(bloomUp[i], index: 2)
            dispatch(enc, upPSO, w: bloomUp[i].width, h: bloomUp[i].height)
            low = bloomUp[i]
        }
        enc.setTexture(hdrTex, index: 0)
        enc.setTexture(bloomUp[0], index: 1)
        enc.setTexture(dustTex, index: 2)
        enc.setTexture(silverTex, index: 3)
        enc.setTexture(cloud ? cloudTex : emptyCloud, index: 4)
        enc.setTexture(outTex, index: 5)
        enc.setBytes(&u, length: MemoryLayout<GargantuaBakeUniforms>.stride, index: 0)
        dispatch(enc, compPSO, w: width, h: height)
        enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        if let err = cb.error { fputs("composite error: \(err)\n", stderr) }

        var rgba16 = [UInt16](repeating: 0, count: width * height * 4)
        outTex.getBytes(&rgba16, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return rgba16
    }

    func to8(_ rgba16: [UInt16]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height * 3)
        for i in 0..<(width * height) {
            out[i * 3 + 0] = UInt8(min(255, (Int(rgba16[i * 4 + 0]) + 128) >> 8))
            out[i * 3 + 1] = UInt8(min(255, (Int(rgba16[i * 4 + 1]) + 128) >> 8))
            out[i * 3 + 2] = UInt8(min(255, (Int(rgba16[i * 4 + 2]) + 128) >> 8))
        }
        return out
    }

    func packRGB48LE(rgba16: [UInt16], into out: inout [UInt16]) {
        for i in 0..<(width * height) {
            out[i * 3 + 0] = rgba16[i * 4 + 0]
            out[i * 3 + 1] = rgba16[i * 4 + 1]
            out[i * 3 + 2] = rgba16[i * 4 + 2]
        }
    }
}

func savePNG(rgb: [UInt8], width: Int, height: Int, to url: URL) throws {
    var rgba = [UInt8](repeating: 255, count: width * height * 4)
    for i in 0..<(width * height) {
        rgba[i * 4] = rgb[i * 3]; rgba[i * 4 + 1] = rgb[i * 3 + 1]; rgba[i * 4 + 2] = rgb[i * 3 + 2]
    }
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let img = rgba.withUnsafeMutableBytes { raw -> CGImage in
        let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: srgb,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }
    let rep = NSBitmapImageRep(cgImage: img)
    try rep.representation(using: .png, properties: [:])!.write(to: url, options: .atomic)
}

func rmse8(_ a: [UInt8], _ b: [UInt8]) -> Double {
    var s = 0.0
    for i in 0..<min(a.count, b.count) { let d = Double(a[i]) - Double(b[i]); s += d * d }
    return (s / Double(max(1, min(a.count, b.count)))).squareRoot()
}

func cloudURL(_ dir: URL?, frame: Int) -> URL? {
    guard let dir else { return nil }
    let u = dir.appendingPathComponent(String(format: "cloud_%04d.exr", frame))
    return FileManager.default.fileExists(atPath: u.path) ? u : nil
}

func cloudItems(_ dir: URL?, frame: Int, total: Int) -> [(URL, Float)] {
    if let u = cloudURL(dir, frame: frame) { return [(u, 1.0)] }
    var out: [(URL, Float)] = []
    if let a = cloudURL(dir, frame: (frame - 1 + total) % total) { out.append((a, 0.5)) }
    if let b = cloudURL(dir, frame: (frame + 1) % total) { out.append((b, 0.5)) }
    if out.count == 1 { out[0].1 = 1.0 }
    return out
}

func main() throws {
    let args = CommandLine.arguments
    guard args.count >= 3 else {
        fputs("usage: --preview <dir> [cloudDir|-] [t...] | --full <mp4> <stats.json> [cloudDir]\n", stderr); exit(2)
    }
    let r = try GargantuaReferenceRenderer()
    let fpsF = Float(r.fps)
    switch args[1] {
    case "--preview":
        let dir = URL(fileURLWithPath: args[2], isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cdir: URL? = (args.count >= 4 && args[3] != "-") ? URL(fileURLWithPath: args[3], isDirectory: true) : nil
        var times: [Float] = args.count >= 5 ? args[4...].compactMap { Float($0) } : [0.0, 1.0, 4.0, 8.0]
        if times.isEmpty { times = [0.0] }
        for t in times {
            let frame = Int((t * fpsF).rounded()) % r.totalFrames
            let items = cloudItems(cdir, frame: frame, total: r.totalFrames)
            let effective: [(URL, Float)] = !items.isEmpty ? items : (cdir.flatMap { cloudURL($0, frame: 0) }.map { [($0, 1.0)] } ?? [])
            let hasCloud = r.loadCloudBlend(effective)
            let s = Date()
            let rgb = r.to8(r.renderFrame(time: t, frameIndex: frame, cloud: hasCloud))
            try savePNG(rgb: rgb, width: r.width, height: r.height, to: dir.appendingPathComponent(String(format: "gargantua_t%05.2f.png", t)))
            print(String(format: "t=%.2f frame=%d cloud=%@ %.2fs", t, frame, hasCloud ? "yes" : "no", Date().timeIntervalSince(s)))
        }
    case "--full":
        guard args.count >= 4 else { exit(2) }
        let mp4 = URL(fileURLWithPath: args[2]), statsURL = URL(fileURLWithPath: args[3])
        let cdir: URL? = (args.count >= 5 && args[4] != "-") ? URL(fileURLWithPath: args[4], isDirectory: true) : nil
        let crf = ProcessInfo.processInfo.environment["CN_GARGANTUA_CRF"] ?? "18"
        try FileManager.default.createDirectory(at: mp4.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ff = Process()
        let ffmpegBin = ProcessInfo.processInfo.environment["FFMPEG_BIN"].flatMap { $0.isEmpty ? nil : $0 }
        let ffmpegArgs = ["-y", "-loglevel", "warning", "-f", "rawvideo", "-pix_fmt", "rgb48le", "-s", "\(r.width)x\(r.height)",
                          "-r", "\(r.fps)", "-i", "pipe:0", "-c:v", "libx265", "-pix_fmt", "yuv420p10le", "-profile:v", "main10",
                          "-preset", "slow", "-crf", crf,
                          "-x265-params", "ref=2:bframes=0:aq-mode=3:psy-rd=1.5:keyint=120:min-keyint=120:log-level=warning",
                          "-tag:v", "hvc1", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                          "-color_range", "tv", "-movflags", "+faststart", mp4.path]
        if let ffmpegBin {
            ff.executableURL = URL(fileURLWithPath: ffmpegBin)
            ff.arguments = ffmpegArgs
        } else {
            ff.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            ff.arguments = ["ffmpeg"] + ffmpegArgs
        }
        let pipe = Pipe()
        ff.standardInput = pipe
        try ff.run()
        let fh = pipe.fileHandleForWriting
        var rgbBuf = [UInt16](repeating: 0, count: r.width * r.height * 3)
        var first8: [UInt8] = [], second8: [UInt8] = [], last8: [UInt8] = [], prevSec8: [UInt8] = []
        var perSec: [Double] = []
        var cloudFrames = 0
        let t0 = Date()
        for i in 0..<r.totalFrames {
            autoreleasepool {
                let hasCloud = r.loadCloudBlend(cloudItems(cdir, frame: i, total: r.totalFrames))
                if hasCloud { cloudFrames += 1 }
                let rgba16 = r.renderFrame(time: Float(i) / fpsF, frameIndex: i, cloud: hasCloud)
                if i == 0 || i == 1 || i == r.totalFrames - 1 || i % r.fps == 0 {
                    let img8 = r.to8(rgba16)
                    if i == 0 { first8 = img8 }
                    if i == 1 { second8 = img8 }
                    if i == r.totalFrames - 1 { last8 = img8 }
                    if i % r.fps == 0 {
                        if !prevSec8.isEmpty { perSec.append(rmse8(prevSec8, img8)) }
                        prevSec8 = img8
                    }
                }
                r.packRGB48LE(rgba16: rgba16, into: &rgbBuf)
                rgbBuf.withUnsafeBytes { raw in
                    fh.write(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: raw.baseAddress!), count: raw.count, deallocator: .none))
                }
                if i % 15 == 0 {
                    let el = Date().timeIntervalSince(t0)
                    print(String(format: "frame %d/%d %.0fs eta %.0fs", i, r.totalFrames, el, el / Double(i + 1) * Double(r.totalFrames - i - 1)))
                    fflush(stdout)
                }
            }
        }
        if !prevSec8.isEmpty { perSec.append(rmse8(prevSec8, first8)) }
        try fh.close()
        ff.waitUntilExit()
        guard ff.terminationStatus == 0 else { fputs("ffmpeg failed\n", stderr); exit(1) }
        let step = rmse8(first8, second8), seam = rmse8(last8, first8)
        let size = ((try? FileManager.default.attributesOfItem(atPath: mp4.path)[.size]) as? NSNumber)?.int64Value ?? 0
        let stats: [String: Any] = [
            "frames": r.totalFrames, "fps": r.fps, "spp": r.samples, "crf": crf, "cloudFrames": cloudFrames,
            "elapsedSeconds": Date().timeIntervalSince(t0), "stepRMSE": step, "seamRMSE": seam,
            "seamToStep": seam / max(1e-6, step), "perSecondRMSE": perSec,
            "minPerSecondRMSE": perSec.min() ?? 0, "fileSizeBytes": size
        ]
        try JSONSerialization.data(withJSONObject: stats, options: [.prettyPrinted, .sortedKeys]).write(to: statsURL, options: .atomic)
        print(String(format: "DONE %d frames in %.1fs step=%.4f seam=%.4f ratio=%.4f minSecRMSE=%.3f size=%lld",
                     r.totalFrames, Date().timeIntervalSince(t0), step, seam, seam / max(1e-6, step), perSec.min() ?? 0, size))
    default:
        exit(2)
    }
}

try main()
