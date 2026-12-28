/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

#define PASS_SHADOW

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 shadowcolor0Out;

//======// Input //===============================================================================//

in vec2 texCoord;
in vec3 vectorData; // Wave coordinates and face index for water, vertex tint otherwise

flat in uint materialID;

//======// Uniform //=============================================================================//

uniform sampler2D gtexture;

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/water/WaterWave.glsl"
#include "/lib/water/Optics.glsl"

vec3 EncodeWaterShadow(vec2 coord, float face) {
	vec3 normal = CalculateWaterTangentNormal(coord).xzy;
	vec3 light = shadowDirWorld;
	if (face > 0.5) light = face < 1.5 ? light.yxz : light.xzy;
	light.y = abs(light.y);
	vec3 ray = refract(-light, normal, 1.0 / WATER_IOR);
	vec3 lightDir = WaterLightDir(light);
	vec2 slope = ray.xz / max(0.1, -ray.y) + lightDir.xz / max(0.1, lightDir.y);

	// Convert derivatives from distorted shadow pixels to the wave plane.
	mat2 surface = mat2(dFdx(coord), dFdy(coord));
	mat2 gradient = mat2(dFdx(slope), dFdy(slope));
	if (abs(determinant(surface)) < EPS) return vec3(waterShadowZero);
	mat2 jac = gradient * inverse(surface);
	vec3 data = vec3(slope, jac[0].x + jac[1].y);
	return saturate(waterShadowZero + (127.0 * rcp255) * (data / waterShadowRange));
}

//======// Main //================================================================================//
void main() {
	if (materialID == MAT_WATER) {
		vec3 data = waterCausticsEnabled ? EncodeWaterShadow(vectorData.xy, vectorData.z) : vec3(waterShadowZero);
		shadowcolor0Out = vec4(data, vectorData.z * rcp255);
		return;
	}

	vec4 albedo = texture(gtexture, texCoord);
	if (albedo.a < max(0.01, alphaTestRef)) discard;

	vec3 tint = vec3(1.0);
	if (albedo.a < 254.5 / 255.0) {
		albedo.rgb *= 1.0 - 0.125 * albedo.a;
		tint = pow(albedo.rgb * vectorData, vec3(approxSqrt(albedo.a + 0.25)));
	}
	shadowcolor0Out = vec4(tint, 0.5);
}
