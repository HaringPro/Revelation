#if !defined INCLUDE_LIB_UNIVERSAL_FETCH
#define INCLUDE_LIB_UNIVERSAL_FETCH

SceneDepth FetchSceneDepth(ivec2 texel, float screenDepth, sampler2D lodDepthTex) {
	#if defined LOD_MOD
		if (screenDepth > 1.0 - EPS) return SceneDepth(texelFetch(lodDepthTex, texel, 0).x, true);
	#endif
	return SceneDepth(screenDepth, false);
}

SceneDepth FetchSceneDepth(ivec2 texel) {
	return FetchSceneDepth(texel, loadDepth0(texel), lodDepthTex0);
}

// depthtex1 includes the hand. Rays that exclude it pair depthtex2 with
// this same distant opaque layer.
SceneDepth FetchOpaqueDepth(ivec2 texel) {
	return FetchSceneDepth(texel, loadDepth1(texel), lodDepthTex1);
}

// Sky motion uses the native projection, even with an empty distant depth.
SceneDepth FetchMotionDepth(ivec2 texel, float screenDepth) {
	#if defined LOD_MOD
		if (screenDepth > 1.0 - EPS && loadMaterialPack(texel).y != MAT_SKY) {
			return FetchSceneDepth(texel, screenDepth, lodDepthTex0);
		}
	#endif
	return SceneDepth(screenDepth, false);
}

// Preserve the center depth at native terrain edges in both checkerboard passes.
// Only fall back to the distant layer when the entire 3x3 footprint is empty.
bool FetchDiffuseDepth(ivec2 texel, out SceneDepth depth) {
	float center = loadDepth0(texel);
	float closest = center;
	for (uint i = 0u; i < 8u; ++i) {
		closest = min(closest, loadDepth0(texel + offset3x3N[i]));
	}

	if (lessThanFLT1(closest)) {
		depth = SceneDepth(center, false);
		return true;
	}
	depth = FetchSceneDepth(texel, center, lodDepthTex0);
	return lessThanFLT1(depth.screenDepth);
}

vec3 FetchBaseColor(ivec2 texel) {
	return sRGBToLinear(loadAlbedo(texel).rgb) * sRGB_2_Rec2020;
}

vec3 FetchGeometryNormal(ivec2 texel) {
	return OctDecodeSnorm(loadNormalPack(texel).xy);
}

vec3 FetchSurfaceNormal(ivec2 texel) {
	return OctDecodeSnorm(loadNormalPack(texel).zw);
}

void FetchWorldNormals(ivec2 texel, out vec3 worldGeoNormal, out vec3 worldNormal) {
	vec4 pack = loadNormalPack(texel);
	worldGeoNormal = OctDecodeSnorm(pack.xy);
	worldNormal = OctDecodeSnorm(pack.zw);
}

vec4 ExtractSpecularTex(uvec4 pack) {
	return vec4(Unpack2x8U(pack.z), Unpack2x8U(pack.w));
}

#endif // INCLUDE_LIB_UNIVERSAL_FETCH
