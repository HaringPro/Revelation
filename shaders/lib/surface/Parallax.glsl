#if !defined INCLUDE_LIB_SURFACE_PARALLAX
#define INCLUDE_LIB_SURFACE_PARALLAX

// Depth increases into the face. Traverse in texels of the selected mip.
struct ParallaxTile {
    ivec2 lo;
    ivec2 hi; // exclusive
    vec2 invSize;
    int mip;
};

struct ParallaxHit {
    vec2 texel;
    float t;
    vec3 normal;
};

// One representable step even at a 16K atlas edge, in texel units.
const float parallaxInset = 1.0 / 512.0;

#ifdef SMOOTH_PARALLAX
// A patch starts at a texel center. Never gather across a sprite edge.
vec4 ParallaxPatch(ivec2 cell, ParallaxTile tile) {
    ivec2 next = cell + 1;
    if (tile.mip == 0 && all(lessThan(next, tile.hi))) {
        return textureGather(normals, vec2(next) * tile.invSize, 3).wzxy;
    }
    next = mix(next, tile.lo, equal(next, tile.hi));
    return vec4(texelFetch(normals, cell, tile.mip).a, texelFetch(normals, ivec2(next.x, cell.y), tile.mip).a,
                texelFetch(normals, ivec2(cell.x, next.y), tile.mip).a, texelFetch(normals, next, tile.mip).a);
}

// Along a line the bilinear height is quadratic. Solve for the first
// crossing even if the ray exits above the surface again within this cell.
float IntersectParallaxPatch(vec4 h, vec2 f, vec2 ray, float entry, out vec2 gradient) {
    float twist = h.w - h.z - h.y + h.x;
    vec2 slope = h.yz - h.xx;
    gradient = slope + twist * f.yx;
    float c = 1.0 - entry - (h.x + dot(slope, f) + twist * f.x * f.y);
    float b = 1.0 + dot(gradient, ray);
    float disc = b * b + 4.0 * c * twist * ray.x * ray.y;
    float denom = b + sqrt(max0(disc));
    // A miss must lie beyond the full ray, even in its last cell.
    float dt = disc >= 0.0 && denom >= EPS ? 2.0 * c / denom : 2.0;
    if (c < EPS) dt = 0.0;
    gradient += twist * ray.yx * dt;
    return entry + dt;
}
#endif

// The long-ray search operates in periodic tile coordinates.
float ParallaxDepth(ParallaxTile tile, vec2 p) {
    vec2 local = fract(p) * vec2(tile.hi - tile.lo);
    ivec2 cell = min(tile.lo + ivec2(local), tile.hi - 1);
    #ifdef SMOOTH_PARALLAX
        vec2 f = fract(local);
        vec4 h = ParallaxPatch(cell, tile);
        vec2 rows = mix(h.xz, h.yw, f.x);
        return 1.0 - mix(rows.x, rows.y, f.y);
    #else
        return 1.0 - texelFetch(normals, cell, tile.mip).a;
    #endif
}

// Each probe spends one step. Use the rest to trace the cells
// immediately preceding the first confirmed crossing.
float ParallaxInterval(ParallaxTile tile, vec2 start, vec2 delta, float span, inout float entry, inout uint steps) {
    // The bottom is a guaranteed endpoint. Reserve steps for the exact walk.
    const uint layers = uint(PARALLAX_MAX_STEPS / 2 - 4);
    float remaining = (1.0 - entry) * span;
    float bias = clamp(0.5 * remaining / float(layers), 1.0, 12.0);
    float limit = 1.0;
    for (uint i = 1u; i < layers; ++i) {
        float k = float(i);
        float t = mix(entry, 1.0, k / (k + bias * (float(layers) - k)));
        --steps;
        if (ParallaxDepth(tile, start + t * delta) <= t) {
            limit = t;
            break;
        }
    }

    entry = max(entry, limit - float(steps - 2u) / span);
    return limit;
}

bool TraceParallaxCells(ParallaxTile tile, vec2 origin, vec2 ray, inout float entry, float limit, uint budget, inout ParallaxHit hit) {
    vec2 f = fract(origin);
    ivec2 firstCell = ivec2(origin - f);
    ivec2 cell = firstCell;
    if (entry > 0.0) {
        vec2 local = mod(vec2(cell - tile.lo), vec2(tile.hi - tile.lo));
        cell = clamp(tile.lo + ivec2(local), tile.lo, tile.hi - 1);
    }
    #ifdef SMOOTH_PARALLAX
        // Only the half-texel shift can put the initial patch outside the tile.
        else cell = mix(cell, tile.hi - 1, lessThan(cell, tile.lo));
    #endif
    ivec2 dir = ivec2(signI(ray));
    vec2 stride = 1.0 / max(abs(ray), vec2(EPS * EPS));
    // Just below zero, fract(origin) can round to one. Measure from the actual edge.
    vec2 next = mix(vec2(firstCell + 1) - origin, f, lessThan(ray, vec2(0.0))) * stride;
    ivec2 wrapEnd = mix(tile.hi, tile.lo - 1, lessThan(dir, ivec2(0)));
    ivec2 wrapStart = mix(tile.lo, tile.hi - 1, lessThan(dir, ivec2(0)));
    next += entry;
    #ifdef SMOOTH_PARALLAX
        vec2 boundary = vec2(lessThan(dir, ivec2(0)));
    #else
        float startT = entry;
        vec2 wall = vec2(0.0);
    #endif

    for (uint i = 0u; i < budget; ++i) {
        float leave = minOf(next);
        #ifdef SMOOTH_PARALLAX
            vec2 gradient;
            float t = IntersectParallaxPatch(ParallaxPatch(cell, tile), f, ray, entry, gradient);
            // Adjacent patches share an edge. Let the entering patch
            // resolve a root rounded exactly to that edge.
            if (t < leave || leave >= limit) {
                if (t > limit) break;
                hit.texel = vec2(cell) + 0.5 + saturate(f + ray * (t - entry));
                hit.t = t;
                hit.normal = vec3(-gradient, 1.0);
                return true;
            }
        #else
            float top = 1.0 - texelFetch(normals, cell, tile.mip).a;
            if (top <= leave || leave >= limit) {
                if (top > limit) break;
                hit.t = max(entry, top);
                // Keep a boundary hit on the column it entered, including
                // negative rays and the final texel of a large atlas.
                hit.texel = vec2(cell) + clamp(f + ray * (hit.t - startT), parallaxInset, 1.0 - parallaxInset);
                hit.normal = top < entry && i > 0u ? vec3(wall, 0.0) : vec3(0.0, 0.0, 1.0);
                return true;
            }
        #endif

        // Crossing a corner advances both axes, skipping zero-length cells.
        bvec2 crossed = lessThanEqual(next, next.yx);
        ivec2 stepCell = mix(ivec2(0), dir, crossed);
        #ifdef SMOOTH_PARALLAX
            f = mix(f + ray * (leave - entry), boundary, crossed);
        #else
            // Columns need the local coordinate only at the hit.
            f -= vec2(stepCell);
            wall = -vec2(stepCell);
        #endif
        cell += stepCell;
        cell = mix(cell, wrapStart, equal(cell, wrapEnd));
        next += mix(vec2(0.0), stride, crossed);
        entry = leave;
    }
    return false;
}

bool TraceParallax(ParallaxTile tile, vec2 origin, vec2 ray, out ParallaxHit hit) {
    #ifdef SMOOTH_PARALLAX
        origin -= 0.5;
    #endif
    // A segment of length L in the L1 norm visits at most ceil(L) + 2 cells.
    // On longer rays, spend half the budget on the nearest cells first.
    const uint maxSteps = uint(PARALLAX_MAX_STEPS);
    float span = dot(abs(ray), vec2(1.0));
    bool longRay = span > float(maxSteps - 2u);
    uint steps = longRay ? maxSteps / 2u : maxSteps;
    float entry = 0.0;
    if (TraceParallaxCells(tile, origin, ray, entry, 1.0, steps, hit)) return true;
    if (!longRay) return false;

    vec2 size = vec2(tile.hi - tile.lo);
    vec2 start = (origin - vec2(tile.lo)) / size;
    vec2 delta = ray / size;
    // The second half pays for both the probes and the final walk.
    float limit = ParallaxInterval(tile, start, delta, span, entry, steps);

    // Retain the bracket endpoint if refinement runs out of precision.
    hit.texel = vec2(tile.lo) + fract(start + delta * limit) * size;
    #ifdef SMOOTH_PARALLAX
        hit.texel += 0.5;
    #endif
    hit.normal = vec3(0.0, 0.0, 1.0);
    hit.t = limit;
    if (entry < limit) {
        vec2 resume = origin + ray * entry;
        TraceParallaxCells(tile, resume, ray, entry, saturate(limit + EPS), steps, hit);
    }
    return true;
}

// The mesh can use any fraction of a sprite (slabs, stairs, rotated or
// mirrored models). Derive texels per block from the two screen gradients.
struct ParallaxSurface {
    vec2 uv;
    vec3 normal;
    float travel;
};

ParallaxSurface EvaluateParallax(vec2 uv, ivec4 rect, int maxMip, vec2 dx, vec2 dy, vec3 tangentPos) {
    ParallaxSurface surface = ParallaxSurface(uv, vec3(0.0, 0.0, 1.0), 0.0);
    mat2 plane = mat2(dFdx(tangentPos.xy), dFdy(tangentPos.xy));
    float viewRange = length(tangentPos);
    if (maxMip < 0 || viewRange >= 64.0 || -tangentPos.z <= 0.001 * viewRange || abs(determinant(plane)) < EPS * EPS) return surface;

    ivec2 size = textureSize(normals, 0);
    vec2 dxPixels = dx * vec2(size);
    vec2 dyPixels = dy * vec2(size);
    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        dxPixels *= renderScale.x;
        dyPixels *= renderScale.y;
    #endif
    float footprintSq = max(sdot(dxPixels), sdot(dyPixels));
    int mip = clamp(int(0.5 * log2(max(1.0, footprintSq)) + 0.5), 0, maxMip);
    rect >>= mip;
    size >>= mip;
    ParallaxTile tile = ParallaxTile(rect.xy, rect.zw, 1.0 / vec2(size), mip);
    vec2 texel = uv * vec2(size);
    vec2 origin = clamp(texel, vec2(tile.lo) + parallaxInset, vec2(tile.hi) - parallaxInset);
    if (any(greaterThan(abs(texel - origin), vec2(0.5 + parallaxInset)))) return surface;

    float scale = PARALLAX_DEPTH * (1.0 - smoothstep(32.0, 64.0, viewRange));
    scale *= smoothstep(0.0, 0.025, -tangentPos.z / viewRange);
    mat2 texels = mat2(dx * vec2(size), dy * vec2(size)) * inverse(plane);
    // A constant UV can acquire a tiny gradient during perspective
    // interpolation. Test relative area so this also works on large atlases.
    float metric = sdot(texels[0]) + sdot(texels[1]);
    if (abs(determinant(texels)) <= maxEps(metric * 0.001)) {
        surface.uv = clamp(texel, vec2(tile.lo) + 0.5, vec2(tile.hi) - 0.5) * tile.invSize;
        return surface;
    }
    vec2 ray = texels * tangentPos.xy * (scale / -tangentPos.z);
    ParallaxHit hit;
    // Match the patch tolerance so an empty height map stays flat at the bottom.
    if (!TraceParallax(tile, origin, ray, hit) || hit.t < EPS || hit.t > 1.0 - EPS) return surface;

    #ifdef SMOOTH_PARALLAX
        // The cell is already wrapped. Only its upper half texel can cross a seam.
        hit.texel -= mix(vec2(0.0), vec2(tile.hi - tile.lo), greaterThanEqual(hit.texel, vec2(tile.hi)));
    #endif
    // Keep the material sample inside the outer texel centers, including
    // the wrap seam of a smooth patch. The ray itself stays unbiased.
    surface.uv = clamp(hit.texel, vec2(tile.lo) + 0.5, vec2(tile.hi) - 0.5) * tile.invSize;
    surface.travel = hit.t * scale / -tangentPos.z;
    #ifdef PARALLAX_BASED_NORMAL
        surface.normal = normalize(vec3((hit.normal.xy * texels) * scale, hit.normal.z));
    #endif

    return surface;
}

#endif // INCLUDE_LIB_SURFACE_PARALLAX
