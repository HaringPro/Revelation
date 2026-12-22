#if !defined INCLUDE_LIB_UNIVERSAL_VERTEX_TRANSFORM
#define INCLUDE_LIB_UNIVERSAL_VERTEX_TRANSFORM

// Geometry passes can use the small uniform set or the full Uniform.glsl.
#if !defined INCLUDE_LIB_UNIVERSAL_UNIFORM
	uniform mat4 gbufferModelViewInverse;
	uniform vec2 taaJitter;
	uniform vec2 renderScale;
#endif

vec3 ModelToViewPos(vec3 modelPos) {
	return transMAD(gl_ModelViewMatrix, modelPos);
}

// Use the same normal matrix for the geometric normal and tangent of the mesh.
vec3 ModelToWorldDir(vec3 modelDir) {
	return mat3(gbufferModelViewInverse) * normalize(gl_NormalMatrix * modelDir);
}

vec4 ViewToClipPos(vec3 viewPos) {
	return ViewToClipPos(viewPos, gl_ProjectionMatrix, CURRENT_JITTER, CURRENT_RENDER_SCALE);
}

vec4 ModelToClipPos(vec3 modelPos) {
	return ViewToClipPos(ModelToViewPos(modelPos));
}

vec4 ModelToClipPos(vec3 modelPos, out vec3 feetPlayerPos) {
	vec3 viewPos = ModelToViewPos(modelPos);
	feetPlayerPos = transMAD(gbufferModelViewInverse, viewPos);
	return ViewToClipPos(viewPos);
}

#endif // INCLUDE_LIB_UNIVERSAL_VERTEX_TRANSFORM
