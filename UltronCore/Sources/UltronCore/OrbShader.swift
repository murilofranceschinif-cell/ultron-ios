/// Os shaders da esfera (Metal), portados do WebGL do OpenUltron. São compilados no aparelho ao abrir,
/// então o projeto não depende do “Metal Toolchain”, que o Xcode 26 baixa à parte.
public enum OrbShader {
    public static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float th, phi, yaw, pitch;
        float ringAng, swirl, time, vl;
        float amp, wk, breathe, morph;
        float ring, heat, bright, ripple;
        float scatter, energy, flush, ember;
        float emberPhase, radius, gain, kind;
        float center, size, scale, core;
        float glitch, wakeU, doneU, pad;
    };

    struct Dot {
        float4 position [[position]];
        float size [[point_size]];
        float4 w;
    };

    static float sstep(float v) { float x = clamp(v, 0.0f, 1.0f); return x * x * x * (x * (6.0f * x - 15.0f) + 10.0f); }

    static float3 rot(float3 p, float yaw, float pitch) {
        float x1 = p.x * cos(yaw) + p.z * sin(yaw);
        float z1 = -p.x * sin(yaw) + p.z * cos(yaw);
        return float3(x1, p.y * cos(pitch) - z1 * sin(pitch), p.y * sin(pitch) + z1 * cos(pitch));
    }

    static float3 warp(float3 p, float phi, float T, float th) {
        float ax = cos(th * 2.0f + 0.6f), az = sin(th * 2.0f + 0.6f);
        float d = (p.x * ax + p.z * az) * 0.5f * T;
        float x = p.x - d * ax, y = p.y, z = p.z - d * az;
        float a = T * (2.6f * y + 1.1f * sin(phi + 1.8f * x));
        float ca = cos(a), sa = sin(a);
        float x2 = x * ca + z * sa; z = -x * sa + z * ca; x = x2;
        float b = T * (1.5f * sin(phi + 1.4f * y) + 0.9f * x);
        float cb = cos(b), sb = sin(b);
        x2 = x * cb - y * sb; y = x * sb + y * cb; x = x2;
        x = x + T * 0.42f * sin(1.3f * y + phi + 0.7f * z);
        y = y + T * 0.22f * sin(1.1f * z - phi + x);
        z = z + T * 0.42f * sin(1.2f * x + phi * 2.0f + 0.5f);
        return float3(x, y, z);
    }

    static float3 scatterf(float3 p, float phi, float s) {
        float dx = sin(3.1f * p.y + 1.7f * p.z + phi) + 0.5f * sin(7.3f * p.z - 5.1f * p.x + 2.0f * phi);
        float dy = sin(2.7f * p.z + 2.3f * p.x - phi) + 0.5f * sin(6.7f * p.x + 4.3f * p.y - phi);
        float dz = sin(3.3f * p.x + 1.9f * p.y + 0.5f * phi) + 0.5f * sin(5.9f * p.y - 6.1f * p.z + phi);
        return p + s * 0.22f * float3(dx, dy, dz);
    }

    static Dot place(float3 P, float4 w, constant Uniforms &u) {
        float pp = 3.4f / (3.4f - P.z);
        float x = u.center + P.x * u.radius * pp, y = u.center + P.y * u.radius * pp;
        Dot o;
        o.position = float4(x / u.size * 2.0f - 1.0f, 1.0f - y / u.size * 2.0f, 0.0f, 1.0f);
        o.size = 1.0f;
        o.w = w;
        return o;
    }

    vertex Dot orb_grain(uint id [[vertex_id]], constant float4 *data [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        const float TAU = 6.28318530718f, PI = 3.14159265359f;
        float4 a0 = data[id * 3], a1 = data[id * 3 + 1], a2 = data[id * 3 + 2];
        float th = u.th;
        if (u.kind > 0.5f && u.kind < 1.5f) {
            float ph = a0.z + a0.w * th * 2.0f;
            float3 P = rot(float3(a0.x * sin(a0.y) * cos(ph), a0.x * cos(a0.y), a0.x * sin(a0.y) * sin(ph)), u.yaw, u.pitch);
            return place(P, float4((0.12f + 0.12f * u.amp) * u.bright * u.gain, 0.0f, 0.0f, 0.0f), u);
        }
        if (u.kind > 1.5f) {
            float f = fract(a1.x + u.emberPhase);
            float er = 0.2f + f * a1.y * (0.55f + 0.35f * u.ember);
            float3 P = rot(float3(sin(a0.y) * cos(a0.z) * er, cos(a0.y) * er - f * f * 0.25f, sin(a0.y) * sin(a0.z) * er), u.yaw * 0.5f, u.pitch);
            float w = u.ember * pow(max(0.0f, 4.0f * f * (1.0f - f)), 1.2f) * sqrt(1.0f - f) * 0.9f * u.gain;
            return place(P, float4(w, 0.0f, 0.0f, 0.0f), u);
        }
        float3 bd = float3(a0.x, a0.y, a0.z);
        float bdep = a0.w, pbright = a1.x, lag = a1.y, lagw = a1.z, s0 = a1.w;
        float even = a2.x, rdelay = a2.y, vv = a2.z, uu = a2.w;
        float T = u.morph;
        float ripple = u.ripple * (0.25f + u.vl);
        float nzb = 0.10f * sin(2.1f * bd.x + 1.3f * bd.y + th * 3.0f) * cos(1.7f * bd.z - 2.0f * th * 3.0f)
            + 0.065f * sin(3.3f * bd.y - 2.2f * bd.z + 2.0f * th * 4.0f + 1.0f)
            + 0.045f * sin(4.1f * bd.z + 2.7f * bd.x - 3.0f * th * 3.0f)
            + 0.10f * (1.0f - 0.6f * T) * cos(5.0f * atan2(bd.z, bd.x) + 2.0f * th + 1.3f * bd.y) * (1.0f - bd.y * bd.y)
            + 0.04f * (1.0f - 0.6f * T) * cos(3.0f * acos(clamp(bd.y, -1.0f, 1.0f)) - th);
        nzb *= 0.13f + 0.3f * T;  // parada é uma esfera de verdade; pensando, ela se deforma
        nzb += ripple * 0.05f * sin(6.0f * bd.y + 4.0f * bd.x + u.time * 9.0f)
            + ripple * 0.03f * sin(8.0f * bd.z - 5.0f * bd.y - u.time * 12.0f);
        if (u.wk >= 0.0f) { nzb += 0.12f * sin(PI * u.wk) * sin(10.0f * bd.y - u.wk * 20.0f); }
        float br = 0.86f * (1.0f + nzb + 0.02f * u.breathe + 0.06f * u.amp) * (1.0f - bdep);
        float3 p = warp(bd * br, u.phi - lag * (0.12f + 0.55f * T), T * (0.85f + 0.3f * lagw), th);
        if (u.scatter > 0.001f) { p = scatterf(p, u.phi, u.scatter * (0.45f + 0.9f * lagw)); }
        float ri = sstep(u.ring * 1.5f - rdelay * 0.5f);
        if (u.ring > 0.001f) {
            float ang = TAU * s0 + u.ringAng * (even > 0.5f ? 1.0f : -1.0f) - lag * 0.6f;
            float rr = 1.08f + 0.035f * vv;
            float3 g = even > 0.5f ? float3(rr * cos(ang), 0.025f * uu, rr * sin(ang)) : float3(rr * cos(ang), rr * sin(ang), 0.025f * uu);
            p = mix(p, g, ri);
        }
        float3 P = rot(p, u.yaw, u.pitch);
        float depth = clamp((P.z + 1.2f) / 2.4f, 0.0f, 1.0f);
        float3 n = rot(bd, u.yaw, u.pitch);
        float lit = clamp(-0.55f * n.x - 0.5f * n.y + 0.67f * n.z, 0.0f, 1.0f);
        float edge = max(0.0f, 1.0f - abs(n.z));
        float shadow = clamp(0.6f * n.x + 0.45f * n.y - 0.2f * n.z, 0.0f, 1.0f) * pow(edge, 1.5f);
        float solid = 1.0f - 0.65f * T;
        float w = (0.05f + 0.75f * pow(lit, 1.4f) * solid + 0.35f * depth * depth * (1.0f - solid)) * (0.55f + 0.45f * pbright);
        w *= (1.0f - 0.55f * lag * T) * u.bright * (1.0f + 0.5f * u.amp + 0.35f * u.heat) * 0.62f;
        float en = u.energy * (1.0f + 0.8f * u.amp);
        float r_ = sqrt(P.x * P.x + P.y * P.y), a_ = atan2(P.y, P.x);
        float arms = 0.5f + 0.5f * cos(2.0f * a_ + 5.5f * r_ - TAU * u.swirl + 0.8f * sin(3.0f * r_ - th));
        float q_ = r_ / (0.62f + 0.18f * T);
        float ew = en * exp(-q_ * q_) * arms * arms * arms * (0.35f + 0.65f * depth);
        ew += u.flush * (0.25f + 0.75f * lit) * (0.5f + 0.5f * sin(4.0f * bd.y - 3.0f * bd.x + 6.0f * th));
        ew *= (0.55f + 0.45f * pbright) * 1.6f * (1.0f - 0.4f * lag * T);
        float rim = (shadow * 0.55f + 0.25f * pow(edge, 5.0f)) * (1.0f - ri) * (1.0f + 1.5f * ripple) * 0.5f;
        return place(P, float4(w, 0.0f, rim, ew) * u.gain, u);
    }

    vertex Dot orb_synapse(uint id [[vertex_id]], constant float4 *data [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        float4 a = data[id];
        Dot o;
        o.position = float4(a.x / u.size * 2.0f - 1.0f, 1.0f - a.y / u.size * 2.0f, 0.0f, 1.0f);
        o.size = 1.0f;
        o.w = float4(a.z, a.w, 0.0f, 0.0f);
        return o;
    }

    fragment float4 orb_add(Dot in [[stage_in]]) { return in.w; }

    struct Quad {
        float4 position [[position]];
        float2 uv;
    };

    vertex Quad orb_quad(uint id [[vertex_id]]) {
        float2 p = float2(float((id << 1) & 2), float(id & 2));
        Quad o;
        o.position = float4(p.x * 2.0f - 1.0f, 1.0f - p.y * 2.0f, 0.0f, 1.0f);
        o.uv = p;
        return o;
    }

    fragment float4 orb_copy(Quad in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) { return t.sample(s, in.uv); }

    // dir.xy: um texel ao longo do eixo; dir.z: sigma em texels
    fragment float4 orb_blur(Quad in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant float4 &dir [[buffer(0)]]) {
        float gap = max(1.0f, dir.z / 3.0f);
        float4 acc = float4(0.0f);
        float tot = 0.0f;
        for (int i = -7; i <= 7; i++) {
            float x = float(i) * gap;
            float w = exp(-0.5f * x * x / (dir.z * dir.z));
            acc += t.sample(s, in.uv + float2(dir.x, dir.y) * x) * w;
            tot += w;
        }
        return acc / tot;
    }

    static float3 ramp(float v) {
        const float3 c1 = float3(70.0f, 3.0f, 6.0f), c2 = float3(190.0f, 16.0f, 18.0f), c3 = float3(255.0f, 60.0f, 40.0f);
        const float3 c4 = float3(255.0f, 150.0f, 110.0f), c5 = float3(255.0f, 238.0f, 228.0f);
        if (v < 0.18f) { return c1 * (v / 0.18f); }
        if (v < 0.42f) { return mix(c1, c2, (v - 0.18f) / 0.24f); }
        if (v < 0.68f) { return mix(c2, c3, (v - 0.42f) / 0.26f); }
        if (v < 0.86f) { return mix(c3, c4, (v - 0.68f) / 0.18f); }
        return mix(c4, c5, clamp((v - 0.86f) / 0.14f, 0.0f, 1.0f));
    }

    static float shockAt(float d, float imp, float strength, constant Uniforms &u) {
        if (imp < 0.0f || imp > 1.0f) { return 0.0f; }
        float rad = (1.0f + 1.4f * sstep(imp)) * u.radius;
        float x = (d - rad) / (6.0f * u.scale + 20.0f * u.scale * imp);
        return strength * pow(max(0.0f, 1.0f - imp), 1.5f) * exp(-x * x);
    }

    static float3 colorAt(float2 p, texture2d<float> ta, texture2d<float> tm, texture2d<float> tw, sampler s, constant Uniforms &u) {
        float2 uv = p / u.size;
        float4 A = ta.sample(s, uv), M = tm.sample(s, uv), W = tw.sample(s, uv);
        float I = 1.3f * A.x + 0.45f * M.x + 3.0f * A.y + 4.0f * M.y + 0.08f * (W.x + W.y);
        float dx = p.x - u.center, dy = p.y - u.center;
        float rr2 = (dx * dx + dy * dy) / (u.radius * u.radius);
        I += (0.12f + 0.6f * u.core + 0.06f * u.breathe) * exp(-rr2 / (0.010f + 0.008f * u.heat)) * 2.6f;
        I += (0.2f + 0.4f * u.core) * exp(-rr2 / 0.35f) * 0.9f;
        float v = 1.0f - exp(-I * 0.55f * (1.0f + 1.3f * u.heat));
        float3 rgb = ramp(v);
        rgb += (1.0f - exp(-(A.z * 1.4f + M.z * 3.0f) * 0.35f)) * float3(205.0f, 18.0f, 42.0f);
        float eI = A.w * 2.2f + M.w * 1.8f;
        rgb += (1.0f - exp(-eI * 0.45f)) * float3(255.0f, 128.0f, 104.0f);
        rgb += (1.0f - exp(-eI * 0.10f)) * float3(120.0f, 100.0f, 92.0f);
        float dist = sqrt(dx * dx + dy * dy);
        rgb += (shockAt(dist, u.wakeU, 1.0f, u) + shockAt(dist, u.doneU, 1.3f, u)) * float3(255.0f, 110.0f, 90.0f);
        float haze = exp(-rr2 / 2.4f);
        rgb += float3(28.0f * haze * (1.0f + 0.6f * u.amp + 0.8f * u.heat), 2.0f * haze + 6.0f * u.heat * haze, 4.0f * haze);
        // Some até a borda do quadro, para o brilho não terminar num quadrado.
        float edge = clamp((0.5f - dist / u.size) / 0.12f, 0.0f, 1.0f);
        return rgb * edge * edge * (3.0f - 2.0f * edge);
    }

    fragment float4 orb_composite(Quad in [[stage_in]], texture2d<float> ta [[texture(0)]], texture2d<float> tm [[texture(1)]],
                              texture2d<float> tw [[texture(2)]], sampler s [[sampler(0)]], constant Uniforms &u [[buffer(0)]]) {
        float2 p = float2(in.position.x, in.position.y);
        float3 rgb = float3(0.0f);
        float g = u.glitch;
        if (g > 0.01f) {
            float shift = (sin(p.y / (37.0f * u.scale) + u.time * 5.0f) * 0.6f + sin(p.y / (11.0f * u.scale) - u.time * 3.0f) * 0.4f) * 10.0f * u.scale * g;
            float2 q = float2(p.x + shift, p.y);
            rgb = colorAt(q, ta, tm, tw, s, u);
            rgb.x = colorAt(q - float2(floor(g * 4.0f * u.scale + 0.5f), 0.0f), ta, tm, tw, s, u).x;
            rgb *= 1.0f - g * (0.22f + 0.06f * sin(u.time * 6.0f));
            float grey = (rgb.x + rgb.y + rgb.z) / 3.0f;
            rgb = rgb * (1.0f - 0.3f * g) + grey * float3(1.1f, 0.35f, 0.45f) * 0.3f * g;
        } else {
            rgb = colorAt(p, ta, tm, tw, s, u);
        }
        float3 c = clamp(rgb / 255.0f, 0.0f, 1.0f);
        return float4(c.x, c.y, c.z, max(c.x, max(c.y, c.z)));
    }
    """
}
