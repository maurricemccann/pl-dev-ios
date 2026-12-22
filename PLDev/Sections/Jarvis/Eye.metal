// GENERATED: do not edit by hand. Psyclaupse's eye, the PC app's own shader (jarvis-os native/src/eye.wgsl) as Metal, written by naga 30.0.2,
// the translator wgpu uses on Apple devices, so the phone and the PC draw from one text. To change the eye, change eye.wgsl and make this again.
// Two edits after naga: the entry points are named eye_vs and eye_fs, and the rest sits in a nameless namespace so no name here can meet
// another .metal file's. The block `Eye` is 80 bytes, twenty floats, in the order EyeDriver.floats writes them (PLDevCore).
// language: metal2.0
#include <metal_stdlib>
#include <simd/simd.h>

using metal::uint;

namespace {

struct Eye {
    metal::float2 center;
    float r;
    float t;
    float amp;
    float level;
    float angle;
    float fold;
    float flush;
    float blink;
    float open;
    float pupil;
    metal::float2 gaze;
    float linear_out;
    float plate;
    metal::packed_float3 tint;
    float pad2_;
};
constant float D = 3.0;
constant float K_IMG = 0.883;
constant float RI = 0.9;
constant float IRIS_A = 0.5;
constant float PUPIL_A = 0.22;
constant float GRID = 0.0142;
constant float PROB = 0.9;
constant float DOT = 1.15;
constant float IRIS_GAIN = 0.35;
constant float LID_A = 0.34;
constant float LID_B = 0.22;
constant float W = 1.12;
constant float HB0_ = 0.68;
constant metal::float3 DEEP = metal::float3(0.788, 0.576, 0.165);
constant metal::float3 PLATE = metal::float3(0.031, 0.027, 0.02);
constant metal::float3 CHAMP = metal::float3(0.957, 0.894, 0.757);
constant metal::float3 HOT = metal::float3(1.0, 0.965, 0.878);
constant metal::float3 TINT = metal::float3(0.788, 0.659, 0.298);
constant metal::float3 AMBER = metal::float3(0.784, 0.573, 0.247);
constant float TO_UNIT = 0.00000000023283064;

metal::uint3 pcg3_(
    metal::uint3 v0_
) {
    metal::uint3 v = {};
    v = (v0_ * 1664525u) + metal::uint3(1013904223u);
    uint _e8 = v.x;
    uint _e10 = v.y;
    uint _e12 = v.z;
    v.x = _e8 + (_e10 * _e12);
    uint _e16 = v.y;
    uint _e18 = v.z;
    uint _e20 = v.x;
    v.y = _e16 + (_e18 * _e20);
    uint _e24 = v.z;
    uint _e26 = v.x;
    uint _e28 = v.y;
    v.z = _e24 + (_e26 * _e28);
    metal::uint3 _e31 = v;
    metal::uint3 _e32 = v;
    v = _e31 ^ (_e32 >> metal::uint3(16u));
    uint _e38 = v.x;
    uint _e40 = v.y;
    uint _e42 = v.z;
    v.x = _e38 + (_e40 * _e42);
    uint _e46 = v.y;
    uint _e48 = v.z;
    uint _e50 = v.x;
    v.y = _e46 + (_e48 * _e50);
    uint _e54 = v.z;
    uint _e56 = v.x;
    uint _e58 = v.y;
    v.z = _e54 + (_e56 * _e58);
    metal::uint3 _e61 = v;
    return _e61;
}

metal::float3 rnd3_(
    metal::int3 c,
    uint salt
) {
    metal::uint3 _e8 = pcg3_(static_cast<metal::uint3>(as_type<metal::int3>(as_type<metal::uint3>(c) + as_type<metal::uint3>(metal::int3(1000)))) ^ metal::uint3(salt));
    return static_cast<metal::float3>(_e8) * TO_UNIT;
}

float h2_(
    metal::int2 c_1
) {
    metal::uint3 _e7 = pcg3_(metal::uint3(static_cast<metal::uint2>(as_type<metal::int2>(as_type<metal::uint2>(c_1) + as_type<metal::uint2>(metal::int2(500)))), 7u));
    return static_cast<float>(_e7.x) * TO_UNIT;
}

metal::int2 naga_f2i32(metal::float2 value) {
    return static_cast<metal::int2>(metal::clamp(value, -2147483600.0, 2147483500.0));
}

float vnoise(
    metal::float2 p_1
) {
    metal::float2 f_1 = {};
    metal::int2 i_3 = naga_f2i32(metal::floor(p_1));
    f_1 = metal::fract(p_1);
    metal::float2 _e5 = f_1;
    metal::float2 _e6 = f_1;
    metal::float2 _e8 = f_1;
    f_1 = (_e5 * _e6) * (metal::float2(3.0) - (2.0 * _e8));
    float _e15 = h2_(i_3);
    float _e20 = h2_(as_type<metal::int2>(as_type<metal::uint2>(i_3) + as_type<metal::uint2>(metal::int2(1, 0))));
    float _e25 = h2_(as_type<metal::int2>(as_type<metal::uint2>(i_3) + as_type<metal::uint2>(metal::int2(0, 1))));
    float _e30 = h2_(as_type<metal::int2>(as_type<metal::uint2>(i_3) + as_type<metal::uint2>(metal::int2(1, 1))));
    float _e32 = f_1.x;
    float _e35 = f_1.x;
    float _e38 = f_1.y;
    return metal::mix(metal::mix(_e15, _e20, _e32), metal::mix(_e25, _e30, _e35), _e38);
}

metal::float3x3 rot_x(
    float a
) {
    float c_2 = metal::cos(a);
    float s = metal::sin(a);
    return metal::float3x3(metal::float3(1.0, 0.0, 0.0), metal::float3(0.0, c_2, s), metal::float3(0.0, -(s), c_2));
}

metal::float3x3 rot_y(
    float a_1
) {
    float c_3 = metal::cos(a_1);
    float s_1 = metal::sin(a_1);
    return metal::float3x3(metal::float3(c_3, 0.0, -(s_1)), metal::float3(0.0, 1.0, 0.0), metal::float3(s_1, 0.0, c_3));
}

metal::float3x3 rot_z(
    float a_2
) {
    float c_4 = metal::cos(a_2);
    float s_2 = metal::sin(a_2);
    return metal::float3x3(metal::float3(c_4, s_2, 0.0), metal::float3(-(s_2), c_4, 0.0), metal::float3(0.0, 0.0, 1.0));
}

float dust2_(
    metal::float2 q,
    float cell,
    float prob,
    float rad,
    float fp
) {
    float acc_1 = 0.0;
    int i_2 = -1;
    int j_1 = {};
    metal::int2 c0_ = naga_f2i32(metal::floor(q / metal::float2(cell)));
    uint2 loop_bound = uint2(4294967295u);
    bool loop_init = true;
    while(true) {
        if (metal::all(loop_bound == uint2(0u))) { break; }
        loop_bound -= uint2(loop_bound.y == 0u, 1u);
        if (!loop_init) {
            int _e64 = i_2;
            i_2 = as_type<int>(as_type<uint>(_e64) + as_type<uint>(1));
        }
        loop_init = false;
        int _e13 = i_2;
        if (_e13 <= 1) {
        } else {
            break;
        }
        {
            j_1 = -1;
            uint2 loop_bound_1 = uint2(4294967295u);
            bool loop_init_1 = true;
            while(true) {
                if (metal::all(loop_bound_1 == uint2(0u))) { break; }
                loop_bound_1 -= uint2(loop_bound_1.y == 0u, 1u);
                if (!loop_init_1) {
                    int _e61 = j_1;
                    j_1 = as_type<int>(as_type<uint>(_e61) + as_type<uint>(1));
                }
                loop_init_1 = false;
                int _e18 = j_1;
                if (_e18 <= 1) {
                } else {
                    break;
                }
                {
                    int _e21 = i_2;
                    int _e22 = j_1;
                    metal::int2 ci = as_type<metal::int2>(as_type<metal::uint2>(c0_) + as_type<metal::uint2>(metal::int2(_e21, _e22)));
                    metal::uint3 _e31 = pcg3_(metal::uint3(static_cast<metal::uint2>(as_type<metal::int2>(as_type<metal::uint2>(ci) + as_type<metal::uint2>(metal::int2(500)))), 3u));
                    if ((static_cast<float>(_e31.x) * TO_UNIT) > prob) {
                        continue;
                    }
                    metal::float2 jt = metal::float2(static_cast<float>(_e31.y), static_cast<float>(_e31.z)) * TO_UNIT;
                    float d = metal::length(q - ((static_cast<metal::float2>(ci) + jt) * cell));
                    float _e49 = acc_1;
                    acc_1 = _e49 + (1.0 - metal::smoothstep(rad - (0.6 * fp), rad + (0.6 * fp), d));
                }
            }
        }
    }
    float _e66 = acc_1;
    return metal::min(_e66, 1.0);
}

}

struct eye_vsInput {
};
struct eye_vsOutput {
    metal::float4 member [[position]];
};
vertex eye_vsOutput eye_vs(
  uint i [[vertex_id]]
) {
    float x = static_cast<float>(as_type<int>(as_type<uint>(as_type<int>(as_type<uint>(static_cast<int>(i & 1u)) * as_type<uint>(4))) - as_type<uint>(1)));
    float y = static_cast<float>(as_type<int>(as_type<uint>(as_type<int>(as_type<uint>(static_cast<int>(i >> 1u)) * as_type<uint>(4))) - as_type<uint>(1)));
    return eye_vsOutput { metal::float4(x, y, 0.0, 1.0) };
}

metal::int3 naga_f2i32(metal::float3 value) {
    return static_cast<metal::int3>(metal::clamp(value, -2147483600.0, 2147483500.0));
}

int naga_mod(int lhs, int rhs) {
    int divisor = metal::select(rhs, 1, (lhs == (-2147483647 - 1) & rhs == -1) | (rhs == 0));
    return lhs - (lhs / divisor) * divisor;
}


struct eye_fsInput {
};
struct eye_fsOutput {
    metal::float4 member_1 [[color(0)]];
};
fragment eye_fsOutput eye_fs(
  metal::float4 pos [[position]]
, constant Eye& eye [[buffer(0)]]
) {
    metal::float3 lid_col = metal::float3(0.0);
    metal::float3 ball = metal::float3(0.0);
    metal::float3 qw = {};
    metal::float3 acc = metal::float3(0.0);
    int i_1 = -1;
    int j = {};
    int k = {};
    metal::float3 p = {};
    float f = {};
    metal::float3 col = {};
    metal::float3 th = metal::float3(0.0);
    int n = 0;
    metal::float3 rgb = {};
    metal::float3 light = metal::float3(-0.4504281, 0.60057086, 0.6606279);
    float _e9 = eye.center.x;
    float _e14 = eye.center.y;
    float _e20 = eye.r;
    metal::float2 q_1 = metal::float2(pos.x - _e9, _e14 - pos.y) / metal::float2(_e20);
    float _e25 = eye.r;
    float fp_1 = 1.0 / _e25;
    float rq = metal::length(q_1);
    float u = metal::clamp(q_1.x / W, -1.0, 1.0);
    float _e38 = eye.open;
    float hb = (HB0_ * _e38) * metal::pow(metal::max(0.0, 1.0 - metal::pow(metal::abs(u), 1.6)), 0.5);
    float _e52 = eye.blink;
    float yu = hb * (1.0 - (1.2 * _e52));
    float _e61 = eye.blink;
    float yl = -(hb) * (1.0 - (0.8 * _e61));
    float cu = yu + (0.42 * hb);
    float cl = yl - (0.26 * hb);
    float d_u = yu - q_1.y;
    float d_l = q_1.y - yl;
    float tip = metal::smoothstep(0.0, 2.0 * fp_1, hb);
    float win_cov = metal::smoothstep(-(fp_1), fp_1, metal::min(d_u, d_l)) * tip;
    float lid_cov = (metal::smoothstep(-(fp_1), fp_1, cu - q_1.y) * metal::smoothstep(-(fp_1), fp_1, q_1.y - cl)) * tip;
    float _e99 = eye.flush;
    float _e105 = eye.level;
    float _e110 = eye.flush;
    metal::float3 halo = ((metal::mix(TINT, AMBER, _e99) * 0.05) * ((0.55 + _e105) + (0.9 * _e110))) * metal::exp(-(metal::max(rq - 0.95, 0.0)) * 3.2);
    if (lid_cov > 0.0) {
        float _e134 = dust2_(q_1, 6.4 * fp_1, 0.7, DOT * fp_1, fp_1);
        float lit = metal::exp(-((cu - q_1.y)) / 0.12);
        lid_col = (DEEP * _e134) * (LID_A + (LID_B * lit));
    }
    if (win_cov > 0.0) {
        metal::float3 o = metal::float3(0.0, 0.0, 3.0);
        metal::float3 dir = metal::normalize(metal::float3(q_1 * K_IMG, 0.0) - o);
        float b = metal::dot(o, dir);
        float cc = metal::dot(o, o);
        float disc = (b * b) - (cc - 1.0);
        if (disc > 0.0) {
            metal::float3 h = o + ((-(b) - metal::sqrt(disc)) * dir);
            metal::float3 hi = o + ((-(b) - metal::sqrt(metal::max((b * b) - (cc - 0.80999994), 0.0))) * dir);
            float _e190 = eye.gaze.y;
            metal::float3x3 _e191 = rot_x(_e190);
            float _e195 = eye.gaze.x;
            metal::float3x3 _e197 = rot_y(-(_e195));
            metal::float3x3 lm = _e191 * _e197;
            metal::float3 l = lm * h;
            metal::float3 li = lm * hi;
            float a2_ = metal::acos(metal::clamp(metal::normalize(li).z, -1.0, 1.0));
            bool iris = a2_ < IRIS_A;
            float _e211 = eye.angle;
            metal::float3x3 _e212 = rot_z(_e211);
            metal::float3 qp = _e212 * (iris ? li : l);
            float band_r = iris ? RI : 1.0;
            float _e220 = eye.amp;
            float _e228 = eye.t;
            float _e238 = eye.t;
            float _e248 = eye.t;
            qw = qp - ((_e220 * 0.12) * metal::float3(metal::sin((3.1 * qp.y) + (1.3 * _e228)), metal::sin((2.7 * qp.z) - (0.9 * _e238)), metal::sin((3.3 * qp.x) + (0.7 * _e248))));
            metal::float3 _e257 = qw;
            qw = metal::normalize(_e257) * band_r;
            float _e263 = eye.r;
            float g = 3.266 / _e263;
            float _e268 = eye.r;
            float pxb = ((K_IMG / _e268) * (D - (iris ? hi.z : h.z))) / D;
            float rd = DOT * pxb;
            metal::float3 _e280 = qw;
            metal::int3 cell_1 = naga_f2i32(metal::floor(_e280 / metal::float3(g)));
            float bowl = iris ? 1.0 : 0.0;
            metal::float3 nd = metal::normalize(iris ? hi : h);
            metal::float3 v_1 = -(dir);
            metal::float3 hn = metal::normalize(light + v_1);
            uint2 loop_bound_2 = uint2(4294967295u);
            bool loop_init_2 = true;
            while(true) {
                if (metal::all(loop_bound_2 == uint2(0u))) { break; }
                loop_bound_2 -= uint2(loop_bound_2.y == 0u, 1u);
                if (!loop_init_2) {
                    int _e457 = i_1;
                    i_1 = as_type<int>(as_type<uint>(_e457) + as_type<uint>(1));
                }
                loop_init_2 = false;
                int _e298 = i_1;
                if (_e298 <= 1) {
                } else {
                    break;
                }
                {
                    j = -1;
                    uint2 loop_bound_3 = uint2(4294967295u);
                    bool loop_init_3 = true;
                    while(true) {
                        if (metal::all(loop_bound_3 == uint2(0u))) { break; }
                        loop_bound_3 -= uint2(loop_bound_3.y == 0u, 1u);
                        if (!loop_init_3) {
                            int _e454 = j;
                            j = as_type<int>(as_type<uint>(_e454) + as_type<uint>(1));
                        }
                        loop_init_3 = false;
                        int _e303 = j;
                        if (_e303 <= 1) {
                        } else {
                            break;
                        }
                        {
                            k = -1;
                            uint2 loop_bound_4 = uint2(4294967295u);
                            bool loop_init_4 = true;
                            while(true) {
                                if (metal::all(loop_bound_4 == uint2(0u))) { break; }
                                loop_bound_4 -= uint2(loop_bound_4.y == 0u, 1u);
                                if (!loop_init_4) {
                                    int _e451 = k;
                                    k = as_type<int>(as_type<uint>(_e451) + as_type<uint>(1));
                                }
                                loop_init_4 = false;
                                int _e308 = k;
                                if (_e308 <= 1) {
                                } else {
                                    break;
                                }
                                {
                                    int _e311 = i_1;
                                    int _e312 = j;
                                    int _e313 = k;
                                    metal::int3 ci_1 = as_type<metal::int3>(as_type<metal::uint3>(cell_1) + as_type<metal::uint3>(metal::int3(_e311, _e312, _e313)));
                                    metal::float3 _e317 = rnd3_(ci_1, 0u);
                                    if (_e317.x > PROB) {
                                        continue;
                                    }
                                    metal::float3 _e322 = rnd3_(ci_1, 1u);
                                    p = (static_cast<metal::float3>(ci_1) + metal::float3(_e317.y, _e317.z, _e322.x)) * g;
                                    metal::float3 _e331 = p;
                                    float lp = metal::length(_e331);
                                    if (metal::abs(lp - band_r) > (0.5 * g)) {
                                        continue;
                                    }
                                    metal::float3 _e338 = p;
                                    p = _e338 * (band_r / lp);
                                    metal::float3 _e347 = qw;
                                    metal::float3 _e348 = p;
                                    f = 1.0 - metal::smoothstep(rd - (0.6 * pxb), rd + (0.6 * pxb), metal::length(_e347 - _e348));
                                    float _e355 = f;
                                    if (_e355 <= 0.0) {
                                        continue;
                                    }
                                    float _e360 = eye.fold;
                                    if (_e360 > 0.01) {
                                        float _e365 = eye.fold;
                                        float _e367 = p.y;
                                        float _e372 = eye.t;
                                        float _e376 = p.x;
                                        float tw = _e365 * ((2.4 * _e367) + (1.1 * metal::sin((0.7 * _e372) + (1.8 * _e376))));
                                        metal::float3x3 _e385 = rot_y(tw);
                                        float _e388 = eye.t;
                                        float _e394 = eye.t;
                                        metal::float3 sn = _e385 * metal::float3(metal::cos(0.21 * _e388), 0.0, metal::sin(0.21 * _e394));
                                        metal::float3 _e401 = p;
                                        float dd = metal::dot(_e401, sn);
                                        float _e415 = eye.fold;
                                        float keep = PROB * metal::mix(1.0, 0.12 + (0.88 * metal::exp((-(dd) * dd) * 60.0)), _e415);
                                        float _e419 = f;
                                        f = _e419 * (1.0 - metal::smoothstep(keep - 0.08, keep + 0.08, _e317.x));
                                    }
                                    float shade = 0.3 * _e322.y;
                                    metal::float3 _e432 = acc;
                                    float _e433 = f;
                                    acc = _e432 + (((_e433 * (0.92 + (0.08 * _e322.z))) * (1.0 + (IRIS_GAIN * bowl))) * metal::mix(DEEP, CHAMP, shade));
                                }
                            }
                        }
                    }
                }
            }
            if (iris) {
                float _e467 = vnoise(metal::float2(metal::atan2(li.y, li.x) * 16.0, a2_ * 6.0));
                metal::float3 _e468 = acc;
                acc = _e468 * (0.72 + (0.4 * _e467));
                metal::float3 _e474 = acc;
                acc = _e474 * metal::mix(1.0, 0.35, metal::smoothstep(0.43, 0.48, a2_));
            } else {
                metal::float3 _e482 = acc;
                float lum_a = metal::dot(_e482, metal::float3(0.2126, 0.7152, 0.0722));
                metal::float3 _e488 = acc;
                acc = metal::mix(_e488, (CHAMP * lum_a) * 1.2, 0.75);
                metal::float3 _e495 = acc;
                float _e500 = vnoise(qp.xy * 14.0);
                acc = _e495 + (CHAMP * (0.17 + (0.05 * _e500)));
            }
            float lam = 0.22 + (0.78 * metal::max(metal::dot(nd, light), 0.0));
            float limb = 0.3 + (0.7 * metal::pow(metal::max(metal::dot(nd, v_1), 0.0), 0.5));
            float fall = lam * limb;
            metal::float3 _e524 = acc;
            col = (_e524 * fall) * 1.2;
            metal::float3 _e529 = col;
            col = _e529 + ((((HOT * metal::pow(metal::max(metal::dot(nd, hn), 0.0), 10.0)) * 0.5) * 0.35) * (iris ? 0.8 : 1.0));
            metal::float3 _e546 = col;
            col = _e546 + ((HOT * metal::pow(metal::max(metal::dot(metal::normalize(h), hn), 0.0), 320.0)) * 1.1);
            if (!(iris)) {
                uint2 loop_bound_5 = uint2(4294967295u);
                bool loop_init_5 = true;
                while(true) {
                    if (metal::all(loop_bound_5 == uint2(0u))) { break; }
                    loop_bound_5 -= uint2(loop_bound_5.y == 0u, 1u);
                    if (!loop_init_5) {
                        int _e682 = n;
                        n = as_type<int>(as_type<uint>(_e682) + as_type<uint>(1));
                    }
                    loop_init_5 = false;
                    int _e564 = n;
                    if (_e564 < 12) {
                    } else {
                        break;
                    }
                    {
                        int _e567 = n;
                        metal::float3 _e572 = rnd3_(metal::int3(_e567, 17, 31), 0u);
                        int _e573 = n;
                        metal::float3 _e584 = rnd3_(metal::int3(naga_mod(as_type<int>(as_type<uint>(as_type<int>(as_type<uint>(_e573) * as_type<uint>(5))) + as_type<uint>(3)), 12), 17, 31), 0u);
                        metal::float3 a_3 = metal::normalize(metal::float3((_e572.x * 2.0) - 1.0, (_e572.y * 2.0) - 1.0, 0.15 + (0.85 * _e572.z)));
                        metal::float3 bb = metal::normalize(metal::float3((_e584.x * 2.0) - 1.0, (_e584.y * 2.0) - 1.0, 0.15 + (0.85 * _e584.z)));
                        if (metal::dot(a_3, bb) < 0.2) {
                            continue;
                        }
                        if (metal::dot(l, a_3 + bb) < 0.0) {
                            continue;
                        }
                        float _e629 = eye.r;
                        float wdt = metal::max(0.007, 1.2 * (K_IMG / _e629));
                        float line = 1.0 - metal::smoothstep(0.5 * wdt, wdt, metal::abs(metal::dot(l, metal::normalize(metal::cross(a_3, bb)))));
                        float _e646 = eye.t;
                        int _e653 = n;
                        float fire = metal::pow(0.5 + (0.5 * metal::sin((_e646 * (1.3 + (2.0 * _e572.z))) + static_cast<float>(_e653))), 6.0);
                        metal::float3 _e663 = th;
                        float _e676 = eye.level;
                        th = _e663 + (((metal::mix(DEEP, CHAMP, 0.6) * line) * (0.02 + (0.22 * fire))) * (0.4 + _e676));
                    }
                }
                metal::float3 _e684 = col;
                metal::float3 _e685 = th;
                col = _e684 + ((_e685 * fall) * metal::smoothstep(IRIS_A, 0.55, a2_));
                metal::float3 _e692 = col;
                col = _e692 + ((metal::mix(DEEP, CHAMP, 0.5) * metal::exp(-((a2_ - IRIS_A)) / 0.06)) * 0.25);
            } else {
                float _e710 = eye.pupil;
                float pa = PUPIL_A * _e710;
                float pm = 1.0 - metal::smoothstep(pa - 0.012, pa + 0.012, a2_);
                float _e726 = eye.flush;
                metal::float3 warm = metal::mix(metal::float3(1.0, 0.85, 0.5), AMBER, _e726);
                metal::float3 _e728 = col;
                col = metal::mix(_e728, metal::float3(0.0), pm);
                metal::float3 _e732 = col;
                float _e746 = eye.level;
                col = _e732 + ((((warm * pm) * metal::exp(-(metal::pow(a2_ / metal::max(pa, 0.001), 2.0)) * 2.0)) * (0.05 + (0.25 * _e746))) * 0.9);
            }
            metal::float3 _e755 = col;
            float _e766 = eye.t;
            float _e772 = vnoise((qp.xy * 9.0) + metal::float2(_e766 * 0.3, 0.0));
            col = _e755 + ((metal::float3(0.05516, 0.040319998, 0.011550001) * fall) * (0.35 + (0.65 * _e772)));
            metal::float3 _e779 = col;
            col = _e779 * metal::mix(metal::float3(1.0), metal::float3(1.0244, 0.85669994, 0.3874), 0.3);
            metal::float3 _e789 = col;
            float _e798 = eye.flush;
            col = _e789 * metal::mix(metal::float3(1.0), metal::float3(1.0976, 0.8022, 0.34579998), _e798 * 0.6);
            float lid_shade = 1.0 - metal::clamp((0.55 * metal::exp(-(d_u) / 0.1)) + (0.35 * metal::exp(-(d_l) / 0.1)), 0.0, 0.8);
            metal::float3 _e821 = col;
            ball = _e821 * lid_shade;
        }
    }
    float behind = (1.0 - lid_cov) * (1.0 - win_cov);
    float _e832 = eye.plate;
    metal::float3 _e834 = lid_col;
    metal::float3 _e841 = ball;
    metal::float3 _e846 = eye.tint;
    rgb = metal::clamp((((halo * behind) + ((((PLATE * _e832) + _e834) * lid_cov) * (1.0 - win_cov))) + (_e841 * win_cov)) * _e846, metal::float3(0.0), metal::float3(1.0));
    float _e856 = eye.linear_out;
    if (_e856 > 0.5) {
        metal::float3 _e859 = rgb;
        rgb = metal::pow(_e859, metal::float3(2.2));
    }
    metal::float3 _e863 = rgb;
    return eye_fsOutput { metal::float4(_e863, 1.0 - behind) };
}
