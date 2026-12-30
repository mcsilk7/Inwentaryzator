#include <metal_stdlib>
using namespace metal;

struct CameraUniforms {
    float3x3 worldToNDC;
    float2 viewportSize;
    float2 cameraCenter;
    float pointsPerMeter;
    float minorGridSpacing;
    float majorGridSpacing;
    float padding;
};

// MARK: - 1. Infinite Procedural Anti-Aliased CAD Grid

struct GridOut {
    float4 position [[position]];
    float2 worldPos;
};

vertex GridOut gridVertex(uint vid [[vertex_id]], constant CameraUniforms &u [[buffer(0)]]) {
    const float2 ndcCorners[6] = {
        float2(-1.0, -1.0), float2( 1.0, -1.0), float2( 1.0,  1.0),
        float2(-1.0, -1.0), float2( 1.0,  1.0), float2(-1.0,  1.0)
    };
    float2 ndc = ndcCorners[vid];
    float2 halfWorld = (u.viewportSize * 0.5) / u.pointsPerMeter;
    GridOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.worldPos = u.cameraCenter + ndc * halfWorld;
    return out;
}

static float gridLineFactor(float2 worldPos, float spacing, float lineWidthPx) {
    float2 coord = worldPos / spacing;
    float2 grid = abs(fract(coord - 0.5) - 0.5) / max(fwidth(coord), float2(1e-5));
    float d = min(grid.x, grid.y);
    return 1.0 - smoothstep(lineWidthPx - 0.5, lineWidthPx + 0.5, d);
}

fragment float4 gridFragment(GridOut in [[stage_in]], constant CameraUniforms &u [[buffer(0)]]) {
    float minorAlpha = gridLineFactor(in.worldPos, u.minorGridSpacing, 1.0) * 0.35;
    float majorAlpha = gridLineFactor(in.worldPos, u.majorGridSpacing, 1.25) * 0.65;

    // Subtle origin crosshair axes (X red-tinted, Y green-tinted).
    float2 fw = max(fwidth(in.worldPos), float2(1e-5));
    float xAxis = 1.0 - smoothstep(0.75, 1.75, abs(in.worldPos.y) / fw.y);
    float yAxis = 1.0 - smoothstep(0.75, 1.75, abs(in.worldPos.x) / fw.x);

    float4 bg = float4(0.985, 0.988, 0.994, 1.0);
    float4 minorCol = float4(0.84, 0.87, 0.91, 1.0);
    float4 majorCol = float4(0.74, 0.79, 0.85, 1.0);

    float4 col = mix(bg, minorCol, minorAlpha);
    col = mix(col, majorCol, majorAlpha);
    col = mix(col, float4(0.90, 0.35, 0.35, 1.0), xAxis * 0.45);
    col = mix(col, float4(0.25, 0.72, 0.42, 1.0), yAxis * 0.45);
    return col;
}

// MARK: - 2. Solid Triangulated Fills (Rooms & Mitered Walls)

struct FillVertexIn {
    float2 position;
    float4 color;
};

struct FillOut {
    float4 position [[position]];
    float4 color;
};

vertex FillOut fillVertex(
    uint vid [[vertex_id]],
    const device FillVertexIn *vertices [[buffer(0)]],
    constant CameraUniforms &u [[buffer(1)]]
) {
    FillVertexIn v = vertices[vid];
    float3 ndc = u.worldToNDC * float3(v.position, 1.0);
    FillOut out;
    out.position = float4(ndc.xy, 0.0, 1.0);
    out.color = v.color;
    return out;
}

fragment float4 fillFragment(FillOut in [[stage_in]]) {
    return in.color;
}

// MARK: - 3. Screen-Space Expanded Anti-Aliased Lines (Arbitrary Width & Dash Patterns)

struct LineVertexIn {
    float2 p0;
    float2 p1;
    float2 corner;
    float thicknessPoints;
    float dashPoints;
    float gapPoints;
    float padding;
    float4 color;
};

struct LineOut {
    float4 position [[position]];
    float4 color;
    float distFromCenterPx;
    float halfWidthPx;
    float alongPx;
    float dashPx;
    float gapPx;
};

vertex LineOut aaLineVertex(
    uint vid [[vertex_id]],
    const device LineVertexIn *vertices [[buffer(0)]],
    constant CameraUniforms &u [[buffer(1)]]
) {
    LineVertexIn v = vertices[vid];
    float3 ndc0 = u.worldToNDC * float3(v.p0, 1.0);
    float3 ndc1 = u.worldToNDC * float3(v.p1, 1.0);

    // Convert NDC to screen points for crisp pixel-exact expansion and AA feathering.
    float2 halfVP = u.viewportSize * 0.5;
    float2 s0 = ndc0.xy * halfVP;
    float2 s1 = ndc1.xy * halfVP;

    float2 seg = s1 - s0;
    float segLen = max(length(seg), 1e-4);
    float2 dir = seg / segLen;
    float2 normal = float2(-dir.y, dir.x);

    float aaFeather = 1.25;
    float halfW = v.thicknessPoints * 0.5;
    float expandW = halfW + aaFeather;

    float2 baseScreen = mix(s0, s1, v.corner.y);
    float2 expandedScreen = baseScreen + normal * (v.corner.x * expandW);
    float2 finalNDC = expandedScreen / halfVP;

    LineOut out;
    out.position = float4(finalNDC, 0.0, 1.0);
    out.color = v.color;
    out.distFromCenterPx = v.corner.x * expandW;
    out.halfWidthPx = halfW;
    out.alongPx = v.corner.y * segLen;
    out.dashPx = v.dashPoints;
    out.gapPx = v.gapPoints;
    return out;
}

fragment float4 aaLineFragment(LineOut in [[stage_in]]) {
    float edgeDist = abs(in.distFromCenterPx) - in.halfWidthPx;
    float alpha = 1.0 - smoothstep(-0.5, 0.75, edgeDist);

    if (in.dashPx > 0.0 && in.gapPx > 0.0) {
        float period = in.dashPx + in.gapPx;
        float posInCycle = fmod(in.alongPx, period);
        float dashAlpha = 1.0 - smoothstep(in.dashPx - 0.5, in.dashPx + 0.5, posInCycle);
        alpha *= dashAlpha;
    }

    if (alpha <= 0.005) {
        discard_fragment();
    }
    return float4(in.color.rgb, in.color.a * alpha);
}

// MARK: - 4. Font Atlas Text Rendering (Dimensions & Room Labels)

struct GlyphVertexIn {
    float2 screenPos;
    float2 uv;
    float4 color;
};

struct GlyphOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
};

vertex GlyphOut glyphVertex(
    uint vid [[vertex_id]],
    const device GlyphVertexIn *vertices [[buffer(0)]],
    constant CameraUniforms &u [[buffer(1)]]
) {
    GlyphVertexIn v = vertices[vid];
    // Convert screen points (+Y down) to Metal NDC (+Y up).
    float2 ndc;
    ndc.x = (v.screenPos.x / u.viewportSize.x) * 2.0 - 1.0;
    ndc.y = 1.0 - (v.screenPos.y / u.viewportSize.y) * 2.0;

    GlyphOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.uv = v.uv;
    out.color = v.color;
    return out;
}

fragment float4 glyphFragment(
    GlyphOut in [[stage_in]],
    texture2d<float> atlas [[texture(0)]],
    sampler atlasSampler [[sampler(0)]]
) {
    float coverage = atlas.sample(atlasSampler, in.uv).r;
    if (coverage <= 0.02) {
        discard_fragment();
    }
    return float4(in.color.rgb, in.color.a * coverage);
}
