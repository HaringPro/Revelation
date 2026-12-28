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

/* RENDERTARGETS: 5 */
out float weatherOut;

//======// Input //===============================================================================//

in vec2 texCoord;
in float vertAlpha;

//======// Uniform //=============================================================================//

uniform sampler2D gtexture;

uniform float alphaTestRef;

uniform vec2 scaledViewSize;
uniform vec2 taaJitter;

//======// Main //================================================================================//
void main() {
	vec2 dx = dFdx(texCoord);
	vec2 dy = dFdy(texCoord);

    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        if (any(greaterThanEqual(gl_FragCoord.xy, scaledViewSize))) {
            discard;
        }
    #endif

	// Grade composites weather after TAA. Keep geometry jittered for depth testing only.
	vec2 uv = texCoord;
	#ifdef SHOULD_APPLY_JITTER
		uv += mat2(dx, dy) * (taaJitter * scaledViewSize * 0.5);
	#endif

	// Alpha-test the original texels before filtering their coverage. Limit the blend
	// to a screen pixel at magnification to retain the shape of the weather sprites.
	vec4 alpha = textureGather(gtexture, uv, 3).wzxy;
	if (maxOf(alpha) < max(alphaTestRef, 0.5 * rcp255)) discard;

	vec2 size = vec2(textureSize(gtexture, 0));
	vec2 footprint = clamp((abs(dx) + abs(dy)) * size, EPS, 1.0);
	vec2 weights = saturate((fract(uv * size - 0.5) - 0.5) / footprint + 0.5);
	float coverage = dot(alpha * step(alphaTestRef, alpha), bilinear(weights)) * vertAlpha;
	if (coverage < 0.5 * rcp255) discard;

	weatherOut = coverage;
}
