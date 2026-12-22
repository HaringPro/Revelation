#if !defined INCLUDE_LIB_SURFACE_RIPPLE
#define INCLUDE_LIB_SURFACE_RIPPLE

// Shared by the offline baker and the runtime sampler. Regenerate both volumes
// with scripts/generate_ripple_lut.py after changing the physical model or layout.
const float rippleCellMeters = 0.2;
const float rippleWaveNumber = 200.0; // rad/m
const float ripplePeriod = 1.0;        // seconds per batch
const float rippleSlopeRange = 1.25;   // signed slope range stored in RG8_SNORM
const float rippleCoarseGain = 4.0;

// The last time slice matches the next batch's first slice after mirroring X
// and shifting by an integer number of texels in both volumes.
const int rippleCells = 8;
const ivec2 rippleShift = ivec2(23, 19); // coarse texels
const ivec3 rippleStride = ivec3(4, 4, 2);
const ivec3 rippleCoarseSize = ivec3(60, 60, 21);
const ivec3 rippleFineSize = ivec3(240, 240, 41);

#ifndef PASS_GEN_RIPPLE_LUT

#define RIPPLE_SCALE 1.0 // [0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0]
#define RIPPLE_INTENSITY 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0 2.5 3.0 3.5 4.0 4.5 5.0]

uniform float rainStrengthCustom;
uniform sampler3D rippleFineTex;
uniform sampler3D rippleCoarseTex;

bool RainRipplesActive() {
	return RIPPLE_INTENSITY > 0.0 && rainStrengthCustom > EPS;
}

// Keep the fractional offset separate from large world coordinates, even at half-step scales.
vec3 RippleCoordinates(vec3 feetPlayerPos, out float mirror) {
	const int halfCellsPerBlock = int(round(2.0 * RIPPLE_SCALE / rippleCellMeters));
	ivec2 halfCells = cameraPositionInt.xz * halfCellsPerBlock;
	vec2 local = (feetPlayerPos.xz + cameraPositionFract.xz) * (0.5 * halfCellsPerBlock) + vec2(halfCells & 1) * 0.5;
	ivec2 cell = (halfCells >> 1) + ivec2(floor(local));
	local = fract(local);

	// A fixed world-space offset breaks up the tiling without sliding the impact points.
	vec2 grid = vec2(cell & 127) + local;
	vec2 drift = sin(mat2(3.0, -1.0, 1.0, 4.0) * grid * (TAU / 128.0));
	float ticks = frameTimeCounter / ripplePeriod;
	float phase = fract(ticks) + 0.375 + dot(drift, vec2(0.125, 0.25));
	int batch = int(ticks) + int(phase);

	// Mirror X on odd batches. The Y shift repeats after 60 batches, including at the hourly clock reset.
	mirror = 1.0 - 2.0 * float(batch & 1);
	ivec2 shift = ivec2((batch & 1) * rippleShift.x, (batch * rippleShift.y) % rippleCoarseSize.y);
	vec2 tile = vec2(cell & (rippleCells - 1)) + local;
	vec2 uv = (tile + 0.32 * vec2(drift.y, -drift.x)) / float(rippleCells);
	uv.x *= mirror;
	return vec3(uv + vec2(shift) / vec2(rippleCoarseSize.xy), fract(phase));
}

vec2 SampleRipple(sampler3D lut, vec3 p, ivec3 size) {
	// XY repeat. Z interpolates from the center of the first slice to the center of the last.
	vec3 uvw = p + (vec3(0.5) - vec3(0.0, 0.0, p.z)) / vec3(size);
	return textureLod(lut, uvw, 0.0).xy;
}

vec2 RippleSlope(vec3 feetPlayerPos, vec3 worldGeoNormal) {
	// At grazing angles a pixel spans more of the surface. Use the plane
	// distance only for level of detail, without dimming a resolved ripple.
	const float wavelength = TAU / (rippleWaveNumber * RIPPLE_SCALE);
	vec3 eyePlayerPos = FeetPlayerToEyePlayerPos(feetPlayerPos);
	float viewDepth = abs(dot(gbufferModelViewInverse[2].xyz, eyePlayerPos));
	float planeHeight = abs(dot(worldGeoNormal, eyePlayerPos));
	float pixelSpan = 2.0 * scaledTexelSize.y * abs(gbufferProjectionInverse[1].y) * sqr(viewDepth);
	float wavePixels = wavelength * min(planeHeight, viewDepth) / maxEps(pixelSpan);
	if (wavePixels <= 0.5) return vec2(0.0);

	float mirror;
	vec3 p = RippleCoordinates(feetPlayerPos, mirror);
	float detail = smoothstep(2.0, 4.0, wavePixels);

	// Compensate for interpolation and undo the extra encoding gain on coarse slopes.
	vec2 slope = vec2(0.0);
	if (detail > 0.0) slope = SampleRipple(rippleFineTex, p, rippleFineSize) * (1.28 * detail);
	if (detail < 1.0) slope += SampleRipple(rippleCoarseTex, p, rippleCoarseSize) * (1.16 / rippleCoarseGain * (1.0 - detail));
	slope.x *= mirror;

	float fade = smoothstep(0.5, 2.0, wavePixels);
	return slope * (fade * sqrt(rainStrengthCustom) * (rippleSlopeRange * RIPPLE_INTENSITY));
}

#endif // PASS_GEN_RIPPLE_LUT

#endif // INCLUDE_LIB_SURFACE_RIPPLE
