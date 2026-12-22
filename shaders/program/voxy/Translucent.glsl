// Keep Voxy patch path stable: do not emit #extension from shared includes.
#define INCLUDE_LIB_UTILITY_COMPAT

#include "/lib/Utility.glsl"
#include "/lib/water/WaterWave.glsl"

layout(location = 0) out vec4 albedoOut;
layout(location = 1) out uvec2 materialOut;
layout(location = 2) out vec4 normalOut;
layout(location = 3) out vec4 waterOut;

vec3 VoxyWorldFaceNormal(uint face) {
	return vec3(
		uint((face >> 1u) == 2u),
		uint((face >> 1u) == 0u),
		uint((face >> 1u) == 1u)
	) * uintBitsToFloat((face << 31u) ^ 0xBF800000u);
}

vec2 VoxyScreenUv(vec2 fragCoord) {
	return fragCoord / vec2(textureSize(vxDepthTexOpaque, 0));
}

float BlueNoise(ivec2 texel, int frame) {
	float base = texelFetch(noisetex, texel & 255, 0).a;
	#if defined(TAA_ENABLED) || SR_ENABLE
		return fract(base + float(frame) * PHI);
	#else
		return base;
	#endif
}

void voxy_emitFragment(VoxyFragmentParameters parameters) {
	ivec2 texelPos = ivec2(gl_FragCoord.xy);
	vec2 screenUv = VoxyScreenUv(gl_FragCoord.xy);

	vec4 baseColor = parameters.sampledColour * parameters.tinting;
	vec2 lightmap = vec2(0.0, saturate((parameters.lightMap.y - 0.03125) * 1.06667));

	uint surfaceID = DecodeMaterialID(int(parameters.customId));
	bool waterMask = surfaceID == MAT_WATER;
	uint materialId = waterMask || surfaceID == MAT_NETHER_PORTAL ? surfaceID : MAT_GLASS;

	vec3 worldGeoNormal = VoxyWorldFaceNormal(parameters.face);
	vec2 encodedNormal = OctEncodeSnorm(worldGeoNormal);

	materialOut.x = Pack2x8U(lightmap);
	materialOut.y = materialId;

	normalOut.xy = normalOut.zw = encodedNormal;

	waterOut = vec4(0.0);

	if (waterMask) {
		vec3 viewPos = ScreenToViewPos(vec3(screenUv, gl_FragCoord.z), vxProjInv, NO_JITTER);
		vec3 feetPlayerPos = transMAD(gbufferModelViewInverse, viewPos);

		vec3 worldDir = normalize(feetPlayerPos - gbufferModelViewInverse[3].xyz);

		mat3 tbnMatrix = BuildOrthonormalBasis(worldGeoNormal);

		vec3 worldPos = feetPlayerPos + cameraPosition;
		vec3 worldNormal = CalculateWaterWorldNormal(worldPos, worldDir, tbnMatrix);

		vec2 encodedWaterNormal = OctEncodeSnorm(worldNormal);
		normalOut.zw = encodedWaterNormal;

		float backScreenDepth = texelFetch(vxDepthTexOpaque, texelPos, 0).x;
		vec3 backViewPos = ScreenToViewPos(vec3(screenUv, backScreenDepth), vxProjInv, NO_JITTER);
		vec3 backFeetPlayerPos = transMAD(gbufferModelViewInverse, backViewPos);

		float waterDepth = distance(feetPlayerPos, backFeetPlayerPos);
		waterOut = vec4(waterDepth * rcp255, Pack2x8(encodedWaterNormal * 0.5 + 0.5), 0.0, 1.0);
	} else {
		albedoOut = baseColor;
	}
}
