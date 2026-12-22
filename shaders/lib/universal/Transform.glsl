#if !defined INCLUDE_LIB_UNIVERSAL_TRANSFORM
#define INCLUDE_LIB_UNIVERSAL_TRANSFORM

// Screen positions are vec3(screenUv, screenDepth). The short forms use the
// current gbuffer. For mixed depth use ScreenToViewPos(screenUv, FetchSceneDepth(texel)).
// Projection.glsl also accepts explicit matrices and NDC jitter offsets.
vec3 ScreenToViewPos(vec3 screenPos) {
	return ScreenToViewPos(screenPos, gbufferProjectionInverse, CURRENT_JITTER);
}

vec3 ScreenToViewPos(vec2 screenUv, float viewZ) {
	return ScreenToViewPos(screenUv, viewZ, gbufferProjectionInverse, CURRENT_JITTER);
}

vec3 ViewToScreenPos(vec3 viewPos) {
	return ViewToScreenPos(viewPos, gbufferProjection, CURRENT_JITTER);
}

vec3 ScreenToViewDir(vec2 screenUv) {
	return ScreenToViewDir(screenUv, gbufferProjectionInverse, CURRENT_JITTER);
}

float ScreenDepthToViewZ(float screenDepth) {
	return ScreenDepthToViewZ(screenDepth, gbufferProjection);
}

float ViewZToScreenDepth(float viewZ) {
	return ViewZToScreenDepth(viewZ, gbufferProjection);
}

vec3 ScreenToViewPos(vec2 screenUv, SceneDepth depth, vec2 jitter) {
	mat4 projectionInverse = depth.isLod ? lodProjectionInv : gbufferProjectionInverse;
	return ScreenToViewPos(vec3(screenUv, depth.screenDepth), projectionInverse, jitter);
}

vec3 ScreenToViewPos(vec2 screenUv, SceneDepth depth) {
	return ScreenToViewPos(screenUv, depth, CURRENT_JITTER);
}

float ScreenDepthToViewZ(SceneDepth depth) {
	return ScreenDepthToViewZ(depth.screenDepth, depth.isLod ? lodProjection : gbufferProjection);
}

// Only convert for screen-space comparisons. Far geometry can lie beyond 1.0.
float SceneToGbufferDepth(SceneDepth depth) {
	return depth.isLod ? ConvertScreenDepth(depth.screenDepth, lodProjection, gbufferProjection) : depth.screenDepth;
}

// Iris coordinate spaces: https://shaders.properties/current/how-to/coordinate_spaces/
// Player positions share world axes. Directions and eye-relative offsets use
// rotation only. The eye offset converts between eye and feet player origins.
vec3 ViewToWorldDir(vec3 viewDir) {
	return mat3(gbufferModelViewInverse) * viewDir;
}

vec3 WorldToViewDir(vec3 worldDir) {
	return mat3(gbufferModelView) * worldDir;
}

vec3 ScreenToWorldDir(vec2 screenUv, mat4 projectionInverse, vec2 jitter) {
	return ViewToWorldDir(ScreenToViewDir(screenUv, projectionInverse, jitter));
}

vec3 ScreenToWorldDir(vec2 screenUv) {
	return ScreenToWorldDir(screenUv, gbufferProjectionInverse, CURRENT_JITTER);
}

vec3 ViewToEyePlayerPos(vec3 viewPos) {
	return ViewToWorldDir(viewPos);
}

vec3 EyePlayerToViewPos(vec3 eyePlayerPos) {
	return WorldToViewDir(eyePlayerPos);
}

vec3 EyePlayerToFeetPlayerPos(vec3 eyePlayerPos) {
	return eyePlayerPos + gbufferModelViewInverse[3].xyz;
}

vec3 FeetPlayerToEyePlayerPos(vec3 feetPlayerPos) {
	return feetPlayerPos - gbufferModelViewInverse[3].xyz;
}

vec3 ViewToFeetPlayerPos(vec3 viewPos) {
	return EyePlayerToFeetPlayerPos(ViewToEyePlayerPos(viewPos));
}

vec3 FeetPlayerToViewPos(vec3 feetPlayerPos) {
	return transMAD(gbufferModelView, feetPlayerPos);
}

vec3 FeetPlayerToWorldPos(vec3 feetPlayerPos) {
	return feetPlayerPos + cameraPosition;
}

vec3 WorldToFeetPlayerPos(vec3 worldPos) {
	return worldPos - cameraPosition;
}

// Test the original gbuffer depth before undoing MC_HAND_DEPTH.
const float HAND_DEPTH_THRESHOLD = 0.56;

bool IsHandDepth(float screenDepth) {
	return screenDepth < HAND_DEPTH_THRESHOLD;
}

bool IsHandDepth(SceneDepth depth) {
	return !depth.isLod && IsHandDepth(depth.screenDepth);
}

float CorrectHandDepth(float screenDepth) {
	return IsHandDepth(screenDepth) ? screenDepth * rcp(MC_HAND_DEPTH) + (0.5 - 0.5 / MC_HAND_DEPTH) : screenDepth;
}

SceneDepth CorrectHandDepth(SceneDepth depth) {
	if (!depth.isLod) depth.screenDepth = CorrectHandDepth(depth.screenDepth);
	return depth;
}

// delta includes the camera movement and any object motion in world axes.
vec3 FeetPlayerToPreviousScreenPos(vec3 feetPlayerPos, vec3 delta, mat4 previousProjection, vec2 previousJitter) {
	vec3 previousViewPos = transMAD(gbufferPreviousModelView, feetPlayerPos + delta);
	return ViewToScreenPos(previousViewPos, previousProjection, previousJitter);
}

vec3 FeetPlayerToPreviousScreenPos(vec3 feetPlayerPos, SceneDepth depth, vec2 previousJitter) {
	vec3 delta = IsHandDepth(depth) ? vec3(0.0) : cameraMovement;
	mat4 previousProjection = depth.isLod ? lodPrevProjection : gbufferPreviousProjection;
	return FeetPlayerToPreviousScreenPos(feetPlayerPos, delta, previousProjection, previousJitter);
}

// Motion vectors use unjittered positions in both frames.
vec3 ReprojectScreenPos(vec2 screenUv, SceneDepth depth) {
	vec3 viewPos = ScreenToViewPos(screenUv, depth, NO_JITTER);
	return FeetPlayerToPreviousScreenPos(ViewToFeetPlayerPos(viewPos), depth, NO_JITTER);
}

vec3 ReprojectScreenPos(vec3 screenPos) {
	return ReprojectScreenPos(screenPos.xy, SceneDepth(screenPos.z, false));
}

#endif // INCLUDE_LIB_UNIVERSAL_TRANSFORM
