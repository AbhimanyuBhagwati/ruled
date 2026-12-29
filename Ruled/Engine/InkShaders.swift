/// The drawing code that runs on the graphics chip. It is compiled when the app starts, so building the app does not
/// need Apple's separate Metal compiler.
///
/// A page does not store colours. It stores how much of each pigment was laid down (`dose`: graphite, blue, red, yellow
/// in the four channels). Only when a page is shown does the paper's tooth decide what that looks like: a light touch
/// reaches the high places, more of it fills the hollows. That keeps the grain sharp at every size and lets one layer
/// build on another the way it does on paper.
let inkShaders = #"""
#include <metal_stdlib>
using namespace metal;

// MARK: Laying down pigment

struct Dab { float2 at; float2 axis; float width; float dose; float grain; uint tool; };
struct Place { float2 scale; float2 offset; float dot; float pad; };   // page points to clip space; size of a dot in points

struct Mark {
    float4 position [[position]];
    float2 q;                       // -1…1 inside the oval
    float edge [[flat]];            // how much of the oval one dot covers
    float dose [[flat]];
    float grain [[flat]];
    float broad [[flat]];           // 0 for a point, 1 for the side of the lead
    uint tool [[flat]];
};

vertex Mark markVertex(uint v [[vertex_id]], uint i [[instance_id]],
                       const device Dab *dabs [[buffer(0)]], constant Place &place [[buffer(1)]]) {
    Dab d = dabs[i];
    float a = max(length(d.axis), 1e-4);
    float2 u = d.axis / a;
    float thin = min(a, d.width);
    // Nothing is drawn thinner than a dot; it gets lighter instead.
    float least = place.dot * 0.62;
    float grow = max(least / thin, 1.0);
    a *= grow;
    float b = d.width * grow;
    float2 corner = float2(v & 1 ? 1 : -1, v & 2 ? 1 : -1);
    float edge = place.dot / min(a, b);
    float2 q = corner * (1 + edge);
    float2 p = d.at + u * a * q.x + float2(-u.y, u.x) * b * q.y;
    Mark out;
    out.position = float4(p * place.scale + place.offset, 0, 1);
    out.q = q;
    out.edge = edge;
    out.dose = d.dose / (grow * grow);
    out.grain = d.grain;
    out.broad = smoothstep(1.6, 4.0, a / b);
    out.tool = d.tool;
    return out;
}

static float hash21(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

static float smoothNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
               mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
}

static float pressed(Mark in) {
    float r = length(in.q);
    float soft = max(in.edge * 0.5, 0.0);
    float p = 1 - smoothstep(0.42 - soft, 1.0 + soft, r);
    // The side of a lead is not smooth: small ridges leave darker streaks along the way it is drawn.
    if (in.broad > 0) {
        float ridge = smoothNoise(float2(in.q.x * 9 + in.grain, 3.7)) * 0.65 + smoothNoise(float2(in.q.x * 23 + in.grain, 9.1)) * 0.35;
        // It presses hardest near the tip and lets go towards the wood.
        float along = mix(1.0, 0.55 + 0.45 * smoothstep(1.0, -0.6, in.q.x), 1.0);
        p *= mix(1.0, (0.45 + 1.1 * ridge) * along, in.broad);
    }
    return p;
}

fragment float4 markFragment(Mark in [[stage_in]]) {
    float d = saturate(pressed(in) * in.dose);
    return d * float4(in.tool == 0, in.tool == 1, in.tool == 2, in.tool == 3);
}

// The line under the hand goes to a layer of its own with one channel, whatever the tool.
fragment float4 trialFragment(Mark in [[stage_in]]) {
    return float4(saturate(pressed(in) * in.dose));
}

fragment float4 rubFragment(Mark in [[stage_in]]) {
    float r = length(in.q);
    float p = 1 - smoothstep(0.80, 1.0 + in.edge * 0.5, r);
    return float4(saturate(p * in.dose));
}

struct Plain { float4 position [[position]]; };
vertex Plain plainVertex(uint v [[vertex_id]]) {
    return { float4(v == 1 ? 3 : -1, v == 2 ? 3 : -1, 0, 1) };
}
fragment float4 clearFragment(Plain in [[stage_in]]) { return float4(0); }

// MARK: Showing a page

struct Look {
    float4 paper;                   // colour of the sheet, linear
    float4 rule;                    // colour of the lines and how strong they are
    float4 margin;                  // colour of the line on the left
    float4 pigment[4];              // graphite, blue, red, yellow
    float4 body;                    // how strongly each covers at most
    float4 soft;                    // how gently a grain of each begins
    float4 desk;                    // what the sheet lies on
    float4 foot;                    // colour of the date and the number at the foot
    float2 page;                    // size of the sheet in points
    float ruleTop, ruleGap;         // first line, distance to the next (0: no lines)
    float ruleBottom, ruleHalf;     // last line, half the thickness
    float marginAt, marginHalf;
    float bite;                     // how rough the paper is for the lead
    float night;                    // 1: light pencils on dark paper
    float mottle;                   // how much the sheet itself varies
    float corner;                   // how round the free corners are
    float gutter;                   // how much the sheet dips towards the binding
    float pad[3];
};

struct Shot {
    float2 origin;                  // where the corner of the sheet lies on the screen, in dots
    float scale;                    // dots to the point
    float trial;                    // 0 none, 1…4 the line under the hand in that pigment, 5 the eraser
    float2 doseScale, doseOffset;   // page points to the coordinates of the dose picture
    float2 trialScale, trialOffset;
    float2 footScale, footOffset;   // the same for what is printed at the foot (0: nothing)
};

// The area under smoothstep from 0 to u.
static float4 ramp(float4 u) {
    float4 c = saturate(u);
    return c * c * c * (1 - 0.5 * c) + max(u - 1, 0.0);
}

// How much of a place is covered, when its heights lie within h ± s. `dose` 0 covers nothing, 1 everything.
static float4 cover(float4 dose, float h, float s, float4 soft) {
    float4 x = dose * (1 + soft) - (1 - h);
    s = max(s, 0.03);
    return saturate((ramp((x + s) / soft) - ramp((x - s) / soft)) * soft / (2 * s));
}

static float line(float at, float half_, float dot) {
    return saturate((half_ + 0.5 * dot - abs(at)) / dot) * min(1.0, 2 * half_ / dot);
}

constexpr sampler tiled(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler flat_(filter::linear, address::clamp_to_edge);

// The sheet with everything on it, in linear light. p is in points from its upper left corner, dot is the size of one
// dot of the screen in points. `through` is 1 for the side that is written on; seen from behind, only a little shows.
static float3 sheet(float2 p, float dot, constant Look &look, constant Shot &shot, float through,
                    texture2d<float> paper, texture2d<float> dose, texture2d<float> foot, texture2d<float> trial, float2 screen) {
    float4 grain = paper.sample(tiled, p / 256);
    float tooth = grain.r - 0.5;
    // Seen from close by, the fibres have fibres of their own.
    float close = smoothstep(3.0, 9.0, shot.scale);
    if (close > 0) tooth = mix(tooth, tooth * 0.86 + (paper.sample(tiled, p.yx / 71 + 0.37).r - 0.5) * 0.42, close);
    float h = 0.5 + tooth * look.bite;
    float s = sqrt(max(grain.g - grain.r * grain.r, 0.0) * 3) * look.bite;

    float mottle = (grain.b - 0.5) * 0.9 + (grain.r - 0.5) * 0.35 - grain.a * 0.12;
    float3 colour = look.paper.rgb * (1 + look.mottle * mottle);

    // The printed lines. The ink of the press sinks in unevenly.
    float print = 1 + (grain.b - 0.5) * 0.5 + (grain.r - 0.5) * 0.45;
    if (look.ruleGap > 0) {
        float n = clamp(round((p.y - look.ruleTop) / look.ruleGap), 0.0, round((look.ruleBottom - look.ruleTop) / look.ruleGap));
        float on = line(p.y - look.ruleTop - n * look.ruleGap, look.ruleHalf, dot);
        colour = mix(colour, look.rule.rgb, saturate(on * look.rule.a * print));
    }
    if (through >= 1) {
        if (look.marginAt > 0) {
            float on = line(p.x - look.marginAt, look.marginHalf, dot);
            colour = mix(colour, look.margin.rgb, saturate(on * look.margin.a * print));
        }
        if (shot.footScale.x > 0) {
            float2 uv = p * shot.footScale + shot.footOffset;
            if (uv.y > 0 && uv.y < 1) colour = mix(colour, look.foot.rgb, saturate(foot.sample(flat_, uv).r * look.foot.a * print));
        }
    }

    float4 laid = dose.sample(flat_, p * shot.doseScale + shot.doseOffset);
    if (shot.trial > 0) {
        float now = trial.sample(flat_, screen * shot.trialScale + shot.trialOffset).r;
        if (shot.trial > 4.5) laid *= 1 - now;
        else {
            float4 one = float4(shot.trial == 1, shot.trial == 2, shot.trial == 3, shot.trial == 4) * now;
            laid = laid + one - laid * one;
        }
    }
    if (any(laid > 0.002)) {
        float4 on = cover(laid, h, s, look.soft);
        on *= look.body * mix(float4(0.66), float4(1), laid) * through;
        // Darker pigments over lighter ones; no pigment makes the paper lighter (or, at night, darker).
        const int order[4] = { 3, 2, 1, 0 };
        for (int i = 0; i < 4; i++) {
            int k = order[i];
            float3 ink = look.pigment[k].rgb;
            ink = mix(min(colour, ink), max(colour, ink), look.night);
            colour = mix(colour, ink, on[k]);
        }
    }
    // Towards the binding the sheet dips.
    return colour * (1 - look.gutter * (0.10 * exp(-p.x / 7) + 0.05 * exp(-p.x / 34)));
}

// How far a place lies outside the sheet, in points; less than 0 inside. The corners away from the binding are round.
static float beyond(float2 p, constant Look &look) {
    float2 half_ = look.page * 0.5;
    float2 q = abs(p - half_) - half_;
    float r = p.x > half_.x ? look.corner : 0;
    q += r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// The desk, the two next sheets looking out from under this one, and the shadow of them all.
static float3 around(float2 p, float2 screen, constant Look &look, texture2d<float> paper) {
    float4 grain = paper.sample(tiled, screen / 1100);
    float out = beyond(p - float2(3.2, 2.6), look);
    float3 colour = look.desk.rgb * (1 + 0.10 * (grain.r - 0.5) + 0.06 * (grain.b - 0.5));
    out = max(out, 0.0);
    colour *= 1 - exp(-out / 13) * 0.30 - exp(-out / 2.6) * 0.24;
    for (int k = 2; k > 0; k--) {
        float o = beyond(p - float2(1.6, 1.3) * k, look);
        float3 edge = look.paper.rgb * (0.90 - 0.07 * k) * (1 - 0.22 * smoothstep(-1.4, 0.0, o));
        colour = mix(colour, edge, saturate(0.5 - o * 2));
    }
    return colour;
}

struct Seen { float4 position [[position]]; };

vertex Seen pageVertex(uint v [[vertex_id]]) {
    return { float4(v == 1 ? 3 : -1, v == 2 ? 3 : -1, 0, 1) };
}

fragment float4 pageFragment(Seen in [[stage_in]], constant Look &look [[buffer(0)]], constant Shot &shot [[buffer(1)]],
                             texture2d<float> paper [[texture(0)]], texture2d<float> dose [[texture(1)]],
                             texture2d<float> foot [[texture(2)]], texture2d<float> trial [[texture(3)]]) {
    float dot = 1 / shot.scale;
    float2 p = (in.position.xy - shot.origin) * dot;
    float on = saturate(0.5 - beyond(p, look) * shot.scale);
    float3 colour = 0;
    if (on < 1) colour = around(p, in.position.xy, look, paper);
    if (on > 0) colour = mix(colour, sheet(p, dot, look, shot, 1, paper, dose, foot, trial, in.position.xy), on);
    return float4(colour, 1);
}

// MARK: Turning a page

// The sheet rolls up over a round bar that is moved from the free edge towards the binding.
struct Turn {
    float2 along;                   // the way across the bar, towards the free edge
    float at;                       // where the bar is on that way, in dots
    float radius;                   // of the bar, in dots
};

fragment float4 turnFragment(Seen in [[stage_in]], constant Look &look [[buffer(0)]], constant Shot &under [[buffer(1)]],
                             constant Shot &over [[buffer(2)]], constant Turn &turn [[buffer(3)]],
                             texture2d<float> paper [[texture(0)]], texture2d<float> underDose [[texture(1)]],
                             texture2d<float> underFoot [[texture(2)]], texture2d<float> nothing [[texture(3)]],
                             texture2d<float> overDose [[texture(4)]], texture2d<float> overFoot [[texture(5)]]) {
    float2 s = in.position.xy;
    float R = max(turn.radius, 0.5);
    float d = dot(s, turn.along) - turn.at;
    float a = asin(clamp(d / R, 0.0, 1.0));
    float rim = saturate(R - d + 0.5);

    // The same dot of the screen may show the sheet twice: its front, flat or rising, and its back, rolled over.
    float2 front = (s + turn.along * ((d > 0 ? R * a : d) - d) - over.origin) / over.scale;
    float2 back = (s + turn.along * ((d > 0 ? R * (M_PI_F - a) : R * M_PI_F - d) - d) - over.origin) / over.scale;
    float frontOut = beyond(front, look), backOut = beyond(back, look);
    float onFront = rim * saturate(0.5 - frontOut / max(fwidth(frontOut), 1e-4));
    float onBack = rim * saturate(0.5 - backOut / max(fwidth(backOut), 1e-4));
    float bend = clamp(d / R, 0.0, 1.0);

    float3 colour = 0;
    if (onBack < 1) {
        if (onFront < 1) {
            float dot = 1 / under.scale;
            float2 p = (s - under.origin) * dot;
            float on = saturate(0.5 - beyond(p, look) * under.scale);
            if (on < 1) colour = around(p, s, look, paper);
            if (on > 0) colour = mix(colour, sheet(p, dot, look, under, 1, paper, underDose, underFoot, nothing, s), on);
            // The rolled sheet keeps the light from what lies next to it.
            float past = (d > R ? d - R : max(backOut * over.scale, 0.0)) / R;
            float reach = saturate((look.page.x - (turn.at - over.origin.x) / over.scale) / 60);
            colour *= 1 - reach * (0.34 * exp(-past * 1.7) + 0.16 * exp(-past * 7));
        }
        if (onFront > 0) {
            float3 c = sheet(front, 1 / over.scale, look, over, 1, paper, overDose, overFoot, nothing, s);
            c *= 1 - 0.30 * bend * bend;
            float past = max(backOut * over.scale, 0.0) / R;
            c *= 1 - 0.26 * exp(-past * 2.6) * saturate((M_PI_F * R - d) / R);
            colour = mix(colour, c, onFront);
        }
    }
    if (onBack > 0) {
        float3 c = sheet(back, 1 / over.scale, look, over, 0.10, paper, overDose, overFoot, nothing, s);
        // Steep at the rim, then a soft gleam where the sheet comes over, then flat and a little in the shade.
        c *= 0.955 + 0.075 * exp(-pow((bend - 0.25) / 0.30, 2)) - 0.33 * pow(bend, 3.0);
        colour = mix(colour, c, onBack);
    }
    return float4(colour, 1);
}
"""#
