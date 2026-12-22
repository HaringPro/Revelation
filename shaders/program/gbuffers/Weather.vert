/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

out vec2 texCoord;
out float vertAlpha;

//======// Uniform //=============================================================================//

uniform mat4 gbufferModelView;
uniform float frameTimeCounter;

#include "/lib/universal/VertexTransform.glsl"

//======// Main //================================================================================//
void main() {
	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0) * vec2(RAIN_SCALE_X, RAIN_SCALE_Y);
	vertAlpha = gl_Color.a;

	vec3 viewPos = ModelToViewPos(gl_Vertex.xyz);
	vec3 feetPlayerPos = transMAD(gbufferModelViewInverse, viewPos);

	// The top of each column leans upwind so precipitation falls downwind.
	float tilt = 0.2 + 0.05 * sin(frameTimeCounter * 0.05);
	feetPlayerPos.xz -= feetPlayerPos.y * tilt * weatherWindDir;

	viewPos = transMAD(gbufferModelView, feetPlayerPos);
	gl_Position = ViewToClipPos(viewPos);
}
