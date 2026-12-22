// Symmetric perspective, clip.w = -view.z. All jitter offsets are in NDC.
// Matrix arguments keep this layer usable in vertex stages and Voxy patches.
const vec2 NO_JITTER = vec2(0.0);

#ifdef SHOULD_APPLY_JITTER
	#define CURRENT_JITTER taaJitter
	#define PREVIOUS_JITTER taaJitterPrev
#else
	#define CURRENT_JITTER NO_JITTER
	#define PREVIOUS_JITTER NO_JITTER
#endif

vec4 ViewToClipPos(vec3 viewPos, mat4 projection) {
	return diagonal4(projection) * viewPos.xyzz + projection[3];
}

vec3 ViewToNdcPos(vec3 viewPos, mat4 projection) {
	return projMAD(projection, viewPos) * rcp(-viewPos.z);
}

vec3 NdcToViewPos(vec3 ndcPos, mat4 projectionInverse) {
	float invW = rcp(projectionInverse[2].w * ndcPos.z + projectionInverse[3].w);
	return projMAD(projectionInverse, ndcPos) * invW;
}

// Use the pass projection here, including the hand's clip-Z scale.
// Render scaling is a viewport transform and does not affect logical screen UVs.
vec4 ViewToClipPos(vec3 viewPos, mat4 projection, vec2 jitter, vec2 scale) {
	vec4 clipPos = ViewToClipPos(viewPos, projection);
	clipPos.xy += jitter * clipPos.w;
	clipPos.xy = clipPos.xy * scale + (scale - 1.0) * clipPos.w;
	return clipPos;
}

vec3 ScreenToNdcPos(vec3 screenPos, vec2 jitter) {
	vec3 ndcPos = screenPos * 2.0 - 1.0;
	ndcPos.xy -= jitter;
	return ndcPos;
}

vec2 ScreenToNdcPos(vec2 screenUv, vec2 jitter) {
	return ScreenToNdcPos(vec3(screenUv, 0.0), jitter).xy;
}

vec3 NdcToScreenPos(vec3 ndcPos, vec2 jitter) {
	ndcPos.xy += jitter;
	return ndcPos * 0.5 + 0.5;
}

vec2 NdcToScreenPos(vec2 ndcPos, vec2 jitter) {
	return NdcToScreenPos(vec3(ndcPos, 0.0), jitter).xy;
}

vec3 ScreenToViewPos(vec3 screenPos, mat4 projectionInverse, vec2 jitter) {
	return NdcToViewPos(ScreenToNdcPos(screenPos, jitter), projectionInverse);
}

vec3 ViewToScreenPos(vec3 viewPos, mat4 projection, vec2 jitter) {
	return NdcToScreenPos(ViewToNdcPos(viewPos, projection), jitter);
}

// A view ray has z = -1. A view direction has unit length.
vec3 ScreenToViewRay(vec2 screenUv, mat4 projectionInverse, vec2 jitter) {
	return vec3(diagonal2(projectionInverse) * ScreenToNdcPos(screenUv, jitter), -1.0);
}

vec3 ScreenToViewPos(vec2 screenUv, float viewZ, mat4 projectionInverse, vec2 jitter) {
	return ScreenToViewRay(screenUv, projectionInverse, jitter) * -viewZ;
}

vec3 ScreenToViewDir(vec2 screenUv, mat4 projectionInverse, vec2 jitter) {
	return normalize(ScreenToViewRay(screenUv, projectionInverse, jitter));
}

// screenDepth is window Z. viewZ is signed, viewDepth = -viewZ is positive.
float ScreenDepthToViewZ(float screenDepth, mat4 projection) {
	return -projection[3].z / (projection[2].z + (screenDepth * 2.0 - 1.0));
}

float ScreenDepthToInvViewDepth(float screenDepth, mat4 projection) {
	return (projection[2].z + (screenDepth * 2.0 - 1.0)) / projection[3].z;
}

float ViewZToScreenDepth(float viewZ, mat4 projection) {
	return 0.5 - (projection[3].z / viewZ + projection[2].z) * 0.5;
}

float ConvertScreenDepth(float screenDepth, mat4 fromProjection, mat4 toProjection) {
	return ViewZToScreenDepth(ScreenDepthToViewZ(screenDepth, fromProjection), toProjection);
}
