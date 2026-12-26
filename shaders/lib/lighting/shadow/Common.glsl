#if !defined INCLUDE_LIB_SHADOW_COMMON
#define INCLUDE_LIB_SHADOW_COMMON

// shadowcolor0.a encodes the water plane (0 = XZ, 1 = YZ, 2 = XY in UNORM8).
// Other materials write 0.5, clear is 1.0.
bool IsWaterShadow(float alpha) {
	return alpha < 2.5 * rcp255;
}

ivec2 ShadowUvToTexel(vec2 uv) {
	return clamp(ivec2(uv * realShadowMapRes), ivec2(0), ivec2(realShadowMapRes) - 1);
}

// Method from GeForceLegend
// https://discord.com/channels/237199950235041794/525510804494221312/1379718853872848896

#define SHADOW_DISTORTION_STRENGTH 4.0 // [1.0 1.5 2.0 2.5 3.0 3.5 4.0 4.5 5.0 5.5 6.0 6.5 7.0 7.5 8.0]

float CalcDistortionFactor(vec2 shadowClipPos) {
	float invClipLength = inversesqrt(sdot(shadowClipPos));
	float distortionCurve = log((exp(SHADOW_DISTORTION_STRENGTH) - 1.0) / invClipLength + 1.0);
	return max0(distortionCurve * invClipLength) * rcp(SHADOW_DISTORTION_STRENGTH);
}

// World-space width of a radial texel under the logarithmic distortion.
float ShadowTexelWidth(vec2 clip) {
	float radius = length(clip) + rcp(exp(SHADOW_DISTORTION_STRENGTH) - 1.0);
	return radius * abs(shadowProjectionInverse[0].x) * (2.0 * SHADOW_DISTORTION_STRENGTH / realShadowMapRes);
}

vec3 DistortShadowClipPos(vec3 shadowClipPos, float distortionFactor) {
	return shadowClipPos * vec3(vec2(distortionFactor), 0.2);
}

vec3 DistortShadowClipPos(vec3 shadowClipPos) {
	return DistortShadowClipPos(shadowClipPos, CalcDistortionFactor(shadowClipPos.xy));
}

// The orthographic shadow projection has w = 1. Distortion is applied once,
// after all offsets or ray steps in undistorted clip space.
vec3 FeetPlayerToShadowClipPos(vec3 feetPlayerPos) {
	vec3 shadowViewPos = transMAD(shadowModelView, feetPlayerPos);
	return projMAD(shadowProjection, shadowViewPos);
}

vec3 WorldToShadowClipDir(vec3 worldDir) {
	return mat3(shadowModelView) * worldDir * diagonal3(shadowProjection);
}

vec3 ShadowClipToScreenPos(vec3 shadowClipPos) {
	return NdcToScreenPos(DistortShadowClipPos(shadowClipPos), NO_JITTER);
}

vec3 FeetPlayerToShadowScreenPos(vec3 feetPlayerPos, out float distortionFactor) {
	vec3 shadowClipPos = FeetPlayerToShadowClipPos(feetPlayerPos);
	distortionFactor = CalcDistortionFactor(shadowClipPos.xy);
	return NdcToScreenPos(DistortShadowClipPos(shadowClipPos, distortionFactor), NO_JITTER);
}

#endif // INCLUDE_LIB_SHADOW_COMMON
