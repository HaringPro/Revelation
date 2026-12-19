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
uniform mat4 gbufferModelViewInverse;

uniform float frameTimeCounter;

uniform vec2 taaJitter;
uniform vec2 renderScale;

//======// Main //================================================================================//
void main() {
	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0) * vec2(RAIN_SCALE_X, RAIN_SCALE_Y);
	vertAlpha = gl_Color.a;

	vec3 viewPos = transMAD(gl_ModelViewMatrix, gl_Vertex.xyz);
    vec3 worldPos = transMAD(gbufferModelViewInverse, viewPos);

    // The top of each column leans upwind so precipitation falls downwind.
    float tilt = 0.2 + 0.05 * sin(frameTimeCounter * 0.05);
    worldPos.xz -= worldPos.y * tilt * weatherWindDir;

    viewPos = transMAD(gbufferModelView, worldPos);
    gl_Position = project(gl_ProjectionMatrix, viewPos);
    #ifdef SHOULD_APPLY_JITTER
        gl_Position.xy += taaJitter * gl_Position.w;
    #endif
    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        gl_Position.xy = gl_Position.xy * renderScale + (renderScale - 1.0) * gl_Position.w;
    #endif
}
