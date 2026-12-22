// Keep Voxy patch path stable: do not emit #extension from shared includes.
#define INCLUDE_LIB_UTILITY_COMPAT

#include "/lib/Utility.glsl"
#include "/lib/surface/Emission.glsl"

layout(location = 0) out vec4 albedoOut;
layout(location = 1) out uvec4 materialOut;
layout(location = 2) out vec4 normalOut;

vec3 VoxyWorldFaceNormal(uint face) {
	return vec3(
		uint((face >> 1u) == 2u),
		uint((face >> 1u) == 0u),
		uint((face >> 1u) == 1u)
	) * uintBitsToFloat((face << 31u) ^ 0xBF800000u);
}

void voxy_emitFragment(VoxyFragmentParameters parameters) {
	vec4 baseColor = parameters.sampledColour * parameters.tinting;
	vec3 worldGeoNormal = VoxyWorldFaceNormal(parameters.face);
	vec2 lightmap = saturate((parameters.lightMap - 0.03125) * 1.06667);

	albedoOut = vec4(baseColor.rgb, 1.0);

	#ifdef WHITE_WORLD
		albedoOut = vec4(1.0);
	#endif

	materialOut.x = Pack2x8U(lightmap);
	uint materialID = DecodeMaterialID(int(parameters.customId));
	materialOut.y = WriteBuiltinMaterial(materialID, baseColor.rgb, vec3(0.0));
	materialOut.zw = uvec2(0u);

	normalOut.xy = OctEncodeSnorm(worldGeoNormal);
	normalOut.zw = normalOut.xy;
}
