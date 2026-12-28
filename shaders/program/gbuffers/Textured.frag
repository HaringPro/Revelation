/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"
#include "/lib/surface/Emission.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 6,7,8 */
layout(location = 0) out vec4 albedoOut;
layout(location = 1) out uvec4 materialOut;
layout(location = 2) out vec4 normalOut;

#if defined PARALLAX && defined PARALLAX_SHADOW
/* RENDERTARGETS: 6,7,8,12 */
layout(location = 3) out float parallaxOffsetOut;
#endif

//======// Input //===============================================================================//

in vec3 feetPlayerPos;

in vec4 vertColor;
in vec2 texCoord;
in vec2 lightmap;

//======// Uniform //=============================================================================//

uniform sampler2D gtexture;
uniform sampler2D specular;

uniform float alphaTestRef;

uniform vec2 scaledViewSize;

//======// Main //================================================================================//
void main() {
    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        if (any(greaterThanEqual(gl_FragCoord.xy, scaledViewSize))) {
            discard;
        }
    #endif

	vec4 albedo = texture(gtexture, texCoord) * vertColor;

	if (albedo.a < alphaTestRef) discard;

	#ifdef WHITE_WORLD
		albedo.rgb = vec3(1.0);
	#endif

	albedoOut = vec4(albedo.rgb, 1.0);

	materialOut.x = Pack2x8U(lightmap);
	materialOut.y = lightmap.x > 0.999 ? WriteBuiltinMaterial(MAT_GLOW, albedo.rgb, vec3(0.0)) : MAT_PARTICLE;

	#if defined MC_SPECULAR_MAP
		vec4 specularTex = texture(specular, texCoord);
		materialOut.z = Pack2x8U(specularTex.xy);
		materialOut.w = Pack2x8U(specularTex.zw);
	#else
		materialOut.zw = uvec2(0);
	#endif

	vec3 worldGeoNormal = normalize(cross(dFdx(feetPlayerPos), dFdy(feetPlayerPos)));

	normalOut.xy = OctEncodeSnorm(worldGeoNormal);
	normalOut.zw = normalOut.xy;

	#if defined PARALLAX && defined PARALLAX_SHADOW
		parallaxOffsetOut = 0.0;
	#endif
}
