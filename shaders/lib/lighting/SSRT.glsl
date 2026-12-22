#if !defined INCLUDE_LIB_LIGHTING_SSRT
#define INCLUDE_LIB_LIGHTING_SSRT

// Reference:
// Morgan McGuire, Michael Mara. "Efficient GPU Screen-Space Ray Tracing". JCGT, 2014.
// https://jcgt.org/published/0003/04/04/paper.pdf

#define SSRT_MAX_SAMPLES 16 // [4 8 12 16 18 20 24 28 32 36 40 48 64 128 256 512]

#define SSRT_REFINEMENT
#define SSRT_REFINEMENT_STEPS 4 // [2 3 4 5 6 7 8 9 10 12 14 16 18 20 22 24 26 28 30 32]

//================================================================================================//

float FetchRayDepth(ivec2 texel) {
	return SceneToGbufferDepth(FetchSceneDepth(texel, loadDepth2(texel), lodDepthTex1));
}

bool ScreenSpaceRaytrace(vec3 viewOrigin, vec3 viewDir, float dither, uint steps, out vec3 hitScreenPos) {
	vec3 screenOrigin = ViewToScreenPos(viewOrigin);

	float maxViewT = step(viewDir.z, 0.0) * 1e23 - (viewOrigin.z + near) / viewDir.z;
	vec3 screenDir = normalize(ViewToScreenPos(viewDir * maxViewT + viewOrigin) - screenOrigin);
	screenDir *= minOf((step(0.0, screenDir) - screenOrigin) / screenDir);

	float rSteps = 1.0 / float(steps);
	vec3 screenStep = screenDir * rSteps;
	float invScreenStepZ = rcp(abs(screenStep.z));

	float compareTolerance = max(abs(screenStep.z), 1e-3 / sqr(viewOrigin.z));

	float t = dither;

	bool hit = false;
	for (uint i = 0u; i < steps; ++i) {
		hitScreenPos = screenOrigin + screenStep * t;

		if (saturate(hitScreenPos.xy) != hitScreenPos.xy) break;

		ivec2 sampleTexel = uvToTexelScaled(hitScreenPos.xy);
		float sampleDepth = FetchRayDepth(sampleTexel);

		float depthDiff = sampleDepth - hitScreenPos.z;
		if (abs(depthDiff + compareTolerance) < compareTolerance) {
			hit = true;
			// hitScreenPos.z = sampleDepth;
			break;
		}

		t += clamp(depthDiff * invScreenStepZ, 0.05, 1.0);
	}

	#ifdef SSRT_REFINEMENT
	if (hit) {
		// Refine hit position (binary search)
		for (uint i = 0u; i < SSRT_REFINEMENT_STEPS; ++i) {
			screenStep *= 0.5;

			ivec2 sampleTexel = uvToTexelScaled(hitScreenPos.xy);
			float sampleDepth = FetchRayDepth(sampleTexel);

			hitScreenPos += signMul(screenStep, sampleDepth - hitScreenPos.z);
		}
	}
	#endif

	return hit;
}

#endif // INCLUDE_LIB_LIGHTING_SSRT
