<*
 Khronos glTF 2.0 PBR material extensions: read and write support.

 Covers KHR_materials_emissive_strength, KHR_materials_sheen,
 KHR_materials_clearcoat, KHR_materials_ior, KHR_materials_unlit,
 KHR_materials_anisotropy, KHR_materials_specular, KHR_materials_transmission,
 KHR_materials_volume, and KHR_materials_dispersion.
*>
module gltf;

import std::collections::object;
import std::math;
import std::math::vector;

<* Extension name for KHR_materials_sheen. *>
const MATERIALS_SHEEN_EXTENSION        = "KHR_materials_sheen";
<* Extension name for KHR_materials_clearcoat. *>
const MATERIALS_CLEARCOAT_EXTENSION    = "KHR_materials_clearcoat";
<* Extension name for KHR_materials_ior. *>
const MATERIALS_IOR_EXTENSION          = "KHR_materials_ior";
<* Extension name for KHR_materials_unlit. *>
const MATERIALS_UNLIT_EXTENSION        = "KHR_materials_unlit";
<* Extension name for KHR_materials_anisotropy. *>
const MATERIALS_ANISOTROPY_EXTENSION   = "KHR_materials_anisotropy";
<* Extension name for KHR_materials_specular. *>
const MATERIALS_SPECULAR_EXTENSION     = "KHR_materials_specular";
<* Extension name for KHR_materials_transmission. *>
const MATERIALS_TRANSMISSION_EXTENSION = "KHR_materials_transmission";
<* Extension name for KHR_materials_volume. *>
const MATERIALS_VOLUME_EXTENSION       = "KHR_materials_volume";
<* Extension name for KHR_materials_dispersion. *>
const MATERIALS_DISPERSION_EXTENSION   = "KHR_materials_dispersion";

// ---------------------------------------------------------------------------
// Read structs & helpers
// ---------------------------------------------------------------------------

<* Parsed KHR_materials_sheen parameters for a material. *>
struct MaterialSheen
{
	<* True when the extension object is present on the material. *>
	bool present;
	<* Linear RGB sheen color factor, default { 0, 0, 0 }. *>
	Vec3 color_factor;
	<* sRGB RGB sheen color texture, default source = -1. *>
	TextureInfo color_texture;
	<* Sheen roughness in [0, 1], default 0.0. *>
	float roughness_factor;
	<* Linear A sheen roughness texture, default source = -1. *>
	TextureInfo roughness_texture;
}

<* Parsed KHR_materials_clearcoat parameters for a material. *>
struct MaterialClearcoat
{
	<* True when the extension object is present on the material. *>
	bool present;
	<* Clearcoat layer intensity in [0, 1], default 0.0. *>
	float factor;
	<* Linear R clearcoat intensity texture, default source = -1. *>
	TextureInfo texture;
	<* Clearcoat roughness in [0, 1], default 0.0. *>
	float roughness_factor;
	<* Linear G clearcoat roughness texture, default source = -1. *>
	TextureInfo roughness_texture;
	<* Tangent-space RGB clearcoat normal texture, default source = -1. *>
	TextureInfo normal_texture;
	<* Scale applied to clearcoat normal XY components, default 1.0. *>
	float normal_scale;
}

<* Parsed KHR_materials_anisotropy parameters for a material. *>
struct MaterialAnisotropy
{
	<* True when the extension object is present on the material. *>
	bool present;
	<* Anisotropy strength in [0, 1], default 0.0. *>
	float strength;
	<* Anisotropy direction rotation in radians CCW from tangent, default 0.0. *>
	float rotation;
	<* Linear RG direction + B strength texture, default source = -1. *>
	TextureInfo texture;
}

<* Parsed KHR_materials_specular parameters for a material. *>
struct MaterialSpecular
{
	<* True when the extension object is present on the material. *>
	bool present;
	<* Linear RGB specular color factor, default { 1, 1, 1 }. *>
	Vec3 color_factor;
	<* sRGB RGB specular color texture, default source = -1. *>
	TextureInfo color_texture;
	<* Specular strength in [0, 1], default 1.0. *>
	float factor;
	<* Linear A specular factor texture, default source = -1. *>
	TextureInfo texture;
}

<* Parsed KHR_materials_transmission parameters for a material. *>
struct MaterialTransmission
{
	<* True when the extension object is present on the material. *>
	bool present;
	<* Percentage of light transmitted through the surface in [0, 1], default 0.0. *>
	float factor;
	<* Linear R transmission texture, default source = -1. *>
	TextureInfo texture;
}

<* Parsed KHR_materials_volume parameters for a material. *>
struct MaterialVolume
{
	<* True when the extension object is present on the material. *>
	bool present;
	<* Linear RGB attenuation color at attenuation_distance, default { 1, 1, 1 }. *>
	Vec3 attenuation_color;
	<* Linear G thickness texture, default source = -1. *>
	TextureInfo thickness_texture;
	<* Volume thickness beneath the surface in meters (>= 0), default 0.0. *>
	float thickness_factor;
	<* Attenuation distance in meters (> 0); <= 0 means +infinity (omitted). *>
	float attenuation_distance;
}

<* Return true when KHR_materials_sheen is present on the material. *>
fn bool Material.has_sheen(self) => self.sheen.present;

<* Return true when KHR_materials_clearcoat is present on the material. *>
fn bool Material.has_clearcoat(self) => self.clearcoat.present;

<* Return true when KHR_materials_unlit is present on the material. *>
fn bool Material.is_unlit(self) => self.unlit;

<* Return true when KHR_materials_anisotropy is present on the material. *>
fn bool Material.has_anisotropy(self) => self.anisotropy.present;

<* Return true when KHR_materials_specular is present on the material. *>
fn bool Material.has_specular(self) => self.specular.present;

<* Return true when KHR_materials_transmission is present on the material. *>
fn bool Material.has_transmission(self) => self.transmission.present;

<* Return true when KHR_materials_volume is present on the material. *>
fn bool Material.has_volume(self) => self.volume.present;

<* Return true when KHR_materials_dispersion is present with a positive dispersion value. *>
fn bool Material.is_dispersive(self) => self.has_dispersion && self.dispersion > 0.0f;

// ---------------------------------------------------------------------------
// Parsing
// ---------------------------------------------------------------------------

fn bool is_json_number(Object* o) @private => o.is_int() || o.is_float();

fn TextureInfo default_pbr_texture() @private
{
	return { .source = -1, .sampler = -1, .rotation = 0, .offset = { 0, 0 }, .scale = { 1.0, 1.0 } };
}

fn MaterialSheen default_material_sheen() @private
{
	MaterialSheen s;
	s.present = false;
	s.color_factor = { 0, 0, 0 };
	s.color_texture = default_pbr_texture();
	s.roughness_factor = 0.0;
	s.roughness_texture = default_pbr_texture();
	return s;
}

fn MaterialClearcoat default_material_clearcoat() @private
{
	return {
		.present = false,
		.factor = 0.0,
		.texture = default_pbr_texture(),
		.roughness_factor = 0.0,
		.roughness_texture = default_pbr_texture(),
		.normal_texture = default_pbr_texture(),
		.normal_scale = 1.0,
	};
}

fn MaterialAnisotropy default_material_anisotropy() @private
{
	return {
		.present = false,
		.strength = 0.0,
		.rotation = 0.0,
		.texture = default_pbr_texture(),
	};
}

fn MaterialSpecular default_material_specular() @private
{
	MaterialSpecular s;
	s.present = false;
	// Write color_factor before color_texture to avoid 4th-lane Vec3 spill.
	s.color_factor = { 1, 1, 1 };
	s.color_texture = default_pbr_texture();
	s.factor = 1.0;
	s.texture = default_pbr_texture();
	return s;
}

fn MaterialTransmission default_material_transmission() @private
{
	return {
		.present = false,
		.factor = 0.0,
		.texture = default_pbr_texture(),
	};
}

fn MaterialVolume default_material_volume() @private
{
	MaterialVolume v;
	v.present = false;
	// Write attenuation_color before thickness_texture to avoid 4th-lane Vec3 spill.
	v.attenuation_color = { 1, 1, 1 };
	v.thickness_texture = default_pbr_texture();
	v.thickness_factor = 0.0;
	v.attenuation_distance = 0.0;
	return v;
}

fn Vec3 parse_json_vec3(Object* ext, String key, Vec3 fallback) @private
{
	if (try arr = ext.get(key) && arr.is_array() && arr.array.len() >= 3)
	{
		Object* c0 = arr.get_at(0);
		Object* c1 = arr.get_at(1);
		Object* c2 = arr.get_at(2);
		if (is_json_number(c0) && is_json_number(c1) && is_json_number(c2))
		{
			return { (float)@num(c0), (float)@num(c1), (float)@num(c2) };
		}
	}
	return fallback;
}

// Resolve a textureInfo JSON object through data.textures to image source + sampler
// while keeping any KHR_texture_transform parsed by TextureInfo.from_json.
fn TextureInfo resolve_pbr_texture(Object* json, Gltf* data) @private
{
	TextureInfo info;
	info = info.from_json(json);
	if (info.source > -1 && (sz)info.source < data.textures.len())
	{
		Texture texture = data.textures[info.source];
		info.source = texture.source;
		info.sampler = texture.sampler;
	}
	return info;
}

<*
 Parse KHR_materials_sheen from a material JSON object.

 @param [&in] material_json : "Material JSON object"
 @param [&in] data : "Partially parsed Gltf whose textures table is already populated"
*>
fn void MaterialSheen.from_json(&self, Object* material_json, Gltf* data)
{
	*self = default_material_sheen();
	@when_extended(material_json, MATERIALS_SHEEN_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.present = true;

			// Write color_factor before color_texture: Vec3 SIMD stores can touch
			// the 4th lane, so writing color_texture afterward preserves its fields.
			self.color_factor = parse_json_vec3(ext, "sheenColorFactor", { 0, 0, 0 });
			self.color_texture = default_pbr_texture();
			if (try ct = ext.get("sheenColorTexture") && ct.is_map())
			{
				self.color_texture = resolve_pbr_texture(ct, data);
			}
			if (try rf = ext.get("sheenRoughnessFactor") && is_json_number(rf))
			{
				self.roughness_factor = (float)@num(rf);
			}
			if (try rt = ext.get("sheenRoughnessTexture") && rt.is_map())
			{
				self.roughness_texture = resolve_pbr_texture(rt, data);
			}
		}
	};
}

<*
 Parse KHR_materials_clearcoat from a material JSON object.

 @param [&in] material_json : "Material JSON object"
 @param [&in] data : "Partially parsed Gltf whose textures table is already populated"
*>
fn void MaterialClearcoat.from_json(&self, Object* material_json, Gltf* data)
{
	*self = default_material_clearcoat();
	@when_extended(material_json, MATERIALS_CLEARCOAT_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.present = true;

			if (try f = ext.get("clearcoatFactor") && is_json_number(f))
			{
				self.factor = (float)@num(f);
			}
			if (try t = ext.get("clearcoatTexture") && t.is_map())
			{
				self.texture = resolve_pbr_texture(t, data);
			}
			if (try rf = ext.get("clearcoatRoughnessFactor") && is_json_number(rf))
			{
				self.roughness_factor = (float)@num(rf);
			}
			if (try rt = ext.get("clearcoatRoughnessTexture") && rt.is_map())
			{
				self.roughness_texture = resolve_pbr_texture(rt, data);
			}
			if (try nt = ext.get("clearcoatNormalTexture") && nt.is_map())
			{
				self.normal_texture = resolve_pbr_texture(nt, data);
				if (try scale = nt.get("scale") && is_json_number(scale))
				{
					self.normal_scale = (float)@num(scale);
				}
			}
		}
	};
}

<*
 Parse KHR_materials_anisotropy from a material JSON object.

 @param [&in] material_json : "Material JSON object"
 @param [&in] data : "Partially parsed Gltf whose textures table is already populated"
*>
fn void MaterialAnisotropy.from_json(&self, Object* material_json, Gltf* data)
{
	*self = default_material_anisotropy();
	@when_extended(material_json, MATERIALS_ANISOTROPY_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.present = true;

			if (try s = ext.get("anisotropyStrength") && is_json_number(s))
			{
				self.strength = (float)@num(s);
			}
			if (try r = ext.get("anisotropyRotation") && is_json_number(r))
			{
				self.rotation = (float)@num(r);
			}
			if (try t = ext.get("anisotropyTexture") && t.is_map())
			{
				self.texture = resolve_pbr_texture(t, data);
			}
		}
	};
}

<*
 Parse KHR_materials_specular from a material JSON object.

 @param [&in] material_json : "Material JSON object"
 @param [&in] data : "Partially parsed Gltf whose textures table is already populated"
*>
fn void MaterialSpecular.from_json(&self, Object* material_json, Gltf* data)
{
	*self = default_material_specular();
	@when_extended(material_json, MATERIALS_SPECULAR_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.present = true;

			// Write color_factor before color_texture to avoid 4th-lane Vec3 spill.
			self.color_factor = parse_json_vec3(ext, "specularColorFactor", { 1, 1, 1 });
			self.color_texture = default_pbr_texture();
			if (try ct = ext.get("specularColorTexture") && ct.is_map())
			{
				self.color_texture = resolve_pbr_texture(ct, data);
			}
			if (try f = ext.get("specularFactor") && is_json_number(f))
			{
				self.factor = (float)@num(f);
			}
			if (try t = ext.get("specularTexture") && t.is_map())
			{
				self.texture = resolve_pbr_texture(t, data);
			}
		}
	};
}

<*
 Parse KHR_materials_transmission from a material JSON object.

 @param [&in] material_json : "Material JSON object"
 @param [&in] data : "Partially parsed Gltf whose textures table is already populated"
*>
fn void MaterialTransmission.from_json(&self, Object* material_json, Gltf* data)
{
	*self = default_material_transmission();
	@when_extended(material_json, MATERIALS_TRANSMISSION_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.present = true;

			if (try f = ext.get("transmissionFactor") && is_json_number(f))
			{
				self.factor = (float)@num(f);
			}
			if (try t = ext.get("transmissionTexture") && t.is_map())
			{
				self.texture = resolve_pbr_texture(t, data);
			}
		}
	};
}

<*
 Parse KHR_materials_volume from a material JSON object.

 @param [&in] material_json : "Material JSON object"
 @param [&in] data : "Partially parsed Gltf whose textures table is already populated"
*>
fn void MaterialVolume.from_json(&self, Object* material_json, Gltf* data)
{
	*self = default_material_volume();
	@when_extended(material_json, MATERIALS_VOLUME_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.present = true;

			// Write attenuation_color before thickness_texture to avoid 4th-lane Vec3 spill.
			self.attenuation_color = parse_json_vec3(ext, "attenuationColor", { 1, 1, 1 });
			self.thickness_texture = default_pbr_texture();
			if (try tt = ext.get("thicknessTexture") && tt.is_map())
			{
				self.thickness_texture = resolve_pbr_texture(tt, data);
			}
			if (try tf = ext.get("thicknessFactor") && is_json_number(tf))
			{
				self.thickness_factor = (float)@num(tf);
			}
			if (try ad = ext.get("attenuationDistance") && is_json_number(ad))
			{
				self.attenuation_distance = (float)@num(ad);
			}
		}
	};
}

// Parse all Khronos PBR material extensions on a Material. Called from Material.from_json.
fn void parse_material_pbr_extensions(Material* self, Object* material_json, Gltf* data) @private
{
	self.has_ior = false;
	self.ior = 1.5f;
	self.unlit = false;
	self.has_dispersion = false;
	self.dispersion = 0.0f;

	@when_extended(material_json, MATERIALS_IOR_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.has_ior = true;
			if (try val = ext.get("ior") && is_json_number(val))
			{
				self.ior = (float)@num(val);
			}
		}
	};

	@when_extended(material_json, MATERIALS_UNLIT_EXTENSION ; Object* ext)
	{
		self.unlit = true;
	};

	@when_extended(material_json, MATERIALS_DISPERSION_EXTENSION ; Object* ext)
	{
		if (ext.is_map())
		{
			self.has_dispersion = true;
			if (try val = ext.get("dispersion") && is_json_number(val))
			{
				self.dispersion = (float)@num(val);
			}
		}
	};

	self.sheen.from_json(material_json, data);
	self.clearcoat.from_json(material_json, data);
	self.anisotropy.from_json(material_json, data);
	self.specular.from_json(material_json, data);
	self.transmission.from_json(material_json, data);
	self.volume.from_json(material_json, data);
}

// ---------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------

<* Builder-side KHR_materials_sheen configuration for a material. *>
struct WriteMaterialSheen
{
	<* True when sheen was configured via set_material_sheen. *>
	bool enabled;
	<* Linear RGB sheen color factor, default { 0, 0, 0 }. *>
	Vec3 color_factor;
	<* sRGB RGB sheen color texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef color_texture;
	<* Sheen roughness factor in [0, 1], default 0.0. *>
	float roughness_factor;
	<* Linear A sheen roughness texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef roughness_texture;
}

<* Builder-side KHR_materials_clearcoat configuration for a material. *>
struct WriteMaterialClearcoat
{
	<* True when clearcoat was configured via set_material_clearcoat. *>
	bool enabled;
	<* Clearcoat intensity in [0, 1], default 0.0. *>
	float factor;
	<* Linear R clearcoat intensity texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef texture;
	<* Clearcoat roughness in [0, 1], default 0.0. *>
	float roughness_factor;
	<* Linear G clearcoat roughness texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef roughness_texture;
	<* Tangent-space RGB clearcoat normal texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef normal_texture;
	<* Clearcoat normal map XY scale, default 1.0. *>
	float normal_scale;
}

<* Builder-side KHR_materials_anisotropy configuration for a material. *>
struct WriteMaterialAnisotropy
{
	<* True when anisotropy was configured via set_material_anisotropy. *>
	bool enabled;
	<* Anisotropy strength in [0, 1], default 0.0. *>
	float strength;
	<* Anisotropy direction rotation in radians CCW from tangent, default 0.0. *>
	float rotation;
	<* Linear RG direction + B strength texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef texture;
}

<* Builder-side KHR_materials_specular configuration for a material. *>
struct WriteMaterialSpecular
{
	<* True when specular was configured via set_material_specular. *>
	bool enabled;
	<* Linear RGB specular color factor, default { 1, 1, 1 }. *>
	Vec3 color_factor;
	<* sRGB RGB specular color texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef color_texture;
	<* Specular strength in [0, 1], default 1.0. *>
	float factor;
	<* Linear A specular factor texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef texture;
}

<* Builder-side KHR_materials_transmission configuration for a material. *>
struct WriteMaterialTransmission
{
	<* True when transmission was configured via set_material_transmission. *>
	bool enabled;
	<* Percentage of light transmitted in [0, 1], default 0.0. *>
	float factor;
	<* Linear R transmission texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef texture;
}

<* Builder-side KHR_materials_volume configuration for a material. *>
struct WriteMaterialVolume
{
	<* True when volume was configured via set_material_volume. *>
	bool enabled;
	<* Linear RGB attenuation color at attenuation_distance, default { 1, 1, 1 }. *>
	Vec3 attenuation_color;
	<* Linear G thickness texture reference, or NO_TEXTURE_REF. *>
	WriteTextureRef thickness_texture;
	<* Volume thickness in meters (>= 0), default 0.0. *>
	float thickness_factor;
	<* Attenuation distance in meters (> 0); <= 0 means +infinity (omitted). *>
	float attenuation_distance;
}

fn WriteMaterialSheen default_write_sheen() @private
{
	WriteMaterialSheen s;
	s.enabled = false;
	s.color_factor = { 0, 0, 0 };
	s.color_texture = NO_TEXTURE_REF;
	s.roughness_factor = 0.0;
	s.roughness_texture = NO_TEXTURE_REF;
	return s;
}

fn WriteMaterialClearcoat default_write_clearcoat() @private
{
	return {
		.enabled = false,
		.factor = 0.0,
		.texture = NO_TEXTURE_REF,
		.roughness_factor = 0.0,
		.roughness_texture = NO_TEXTURE_REF,
		.normal_texture = NO_TEXTURE_REF,
		.normal_scale = 1.0,
	};
}

fn WriteMaterialAnisotropy default_write_anisotropy() @private
{
	return {
		.enabled = false,
		.strength = 0.0,
		.rotation = 0.0,
		.texture = NO_TEXTURE_REF,
	};
}

fn WriteMaterialSpecular default_write_specular() @private
{
	WriteMaterialSpecular s;
	s.enabled = false;
	// Write color_factor before color_texture to avoid 4th-lane Vec3 spill.
	s.color_factor = { 1, 1, 1 };
	s.color_texture = NO_TEXTURE_REF;
	s.factor = 1.0;
	s.texture = NO_TEXTURE_REF;
	return s;
}

fn WriteMaterialTransmission default_write_transmission() @private
{
	return {
		.enabled = false,
		.factor = 0.0,
		.texture = NO_TEXTURE_REF,
	};
}

fn WriteMaterialVolume default_write_volume() @private
{
	WriteMaterialVolume v;
	v.enabled = false;
	// Write attenuation_color before thickness_texture to avoid 4th-lane Vec3 spill.
	v.attenuation_color = { 1, 1, 1 };
	v.thickness_texture = NO_TEXTURE_REF;
	v.thickness_factor = 0.0;
	v.attenuation_distance = 0.0;
	return v;
}

<*
 Set KHR_materials_emissive_strength on a material.

 Values equal to 1.0 (the glTF default) omit the extension from the output
 unless force_emit is true (e.g. when animated via KHR_animation_pointer).

 @param material : "Index returned by add_material"
 @param strength : "Non-negative multiplier for emissiveFactor (1.0 is default)"
 @param force_emit : "Emit KHR_materials_emissive_strength even when strength == 1.0"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require strength >= 0.0f : "Emissive strength must be non-negative"
*>
fn void GltfBuilder.set_material_emissive_strength(&self, uint material, float strength, bool force_emit = false)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.emissive_strength = strength;
	target.force_emit_emissive_strength = force_emit;
}

<*
 Set KHR_materials_ior on a material.

 Values equal to 1.5 (the glTF dielectric default) omit the extension from the
 output. Skipped when the material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param ior : "Non-negative index of refraction (1.5 is default)"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require ior >= 0.0f : "IOR must be non-negative"
*>
fn void GltfBuilder.set_material_ior(&self, uint material, float ior)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.has_ior = true;
	target.ior = ior;
}

<*
 Enable or disable KHR_materials_unlit on a material.

 Per the Khronos specification, an unlit material skips KHR_materials_sheen,
 KHR_materials_clearcoat, KHR_materials_ior, KHR_materials_anisotropy,
 KHR_materials_specular, KHR_materials_transmission, KHR_materials_volume,
 and KHR_materials_dispersion during serialization.

 @param material : "Index returned by add_material"
 @param unlit : "True to mark the material unlit, false to clear it"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
*>
fn void GltfBuilder.set_material_unlit(&self, uint material, bool unlit = true)
{
	self.materials.get_ref(material).unlit = unlit;
}

<*
 Enable KHR_materials_sheen on a material.

 Fields left at their spec defaults are omitted from JSON. Skipped when the
 material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param color_factor : "Linear RGB sheen color factor, default { 0, 0, 0 }"
 @param color_texture : "sRGB RGB sheen color texture, or NO_TEXTURE_REF"
 @param roughness_factor : "Sheen roughness factor in [0, 1], default 0.0"
 @param roughness_texture : "Linear A sheen roughness texture, or NO_TEXTURE_REF"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require roughness_factor >= 0.0f && roughness_factor <= 1.0f : "Sheen roughness out of [0, 1]"
*>
fn void GltfBuilder.set_material_sheen(
	&self, uint material,
	Vec3 color_factor = { 0, 0, 0 },
	WriteTextureRef color_texture = NO_TEXTURE_REF,
	float roughness_factor = 0.0,
	WriteTextureRef roughness_texture = NO_TEXTURE_REF
)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.sheen.enabled = true;
	// Write color_factor before color_texture to avoid 4th-lane Vec3 spill.
	target.sheen.color_factor = color_factor;
	target.sheen.color_texture = color_texture;
	target.sheen.roughness_factor = roughness_factor;
	target.sheen.roughness_texture = roughness_texture;
}

<*
 Enable KHR_materials_clearcoat on a material.

 Fields left at their spec defaults are omitted from JSON. Skipped when the
 material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param factor : "Clearcoat intensity in [0, 1], default 0.0"
 @param texture : "Linear R clearcoat intensity texture, or NO_TEXTURE_REF"
 @param roughness_factor : "Clearcoat roughness in [0, 1], default 0.0"
 @param roughness_texture : "Linear G clearcoat roughness texture, or NO_TEXTURE_REF"
 @param normal_texture : "Tangent-space RGB clearcoat normal texture, or NO_TEXTURE_REF"
 @param normal_scale : "Clearcoat normal map XY scale, default 1.0"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require factor >= 0.0f && factor <= 1.0f : "Clearcoat factor out of [0, 1]"
 @require roughness_factor >= 0.0f && roughness_factor <= 1.0f : "Clearcoat roughness out of [0, 1]"
*>
fn void GltfBuilder.set_material_clearcoat(
	&self, uint material,
	float factor = 0.0,
	WriteTextureRef texture = NO_TEXTURE_REF,
	float roughness_factor = 0.0,
	WriteTextureRef roughness_texture = NO_TEXTURE_REF,
	WriteTextureRef normal_texture = NO_TEXTURE_REF,
	float normal_scale = 1.0
)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.clearcoat = {
		.enabled = true,
		.factor = factor,
		.texture = texture,
		.roughness_factor = roughness_factor,
		.roughness_texture = roughness_texture,
		.normal_texture = normal_texture,
		.normal_scale = normal_scale,
	};
}

<*
 Enable KHR_materials_anisotropy on a material.

 Fields left at their spec defaults are omitted from JSON. Skipped when the
 material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param strength : "Anisotropy strength in [0, 1], default 0.0"
 @param rotation : "Direction rotation in radians CCW from tangent, default 0.0"
 @param texture : "Linear RG direction + B strength texture, or NO_TEXTURE_REF"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require strength >= 0.0f && strength <= 1.0f : "Anisotropy strength out of [0, 1]"
*>
fn void GltfBuilder.set_material_anisotropy(
	&self, uint material,
	float strength = 0.0,
	float rotation = 0.0,
	WriteTextureRef texture = NO_TEXTURE_REF
)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.anisotropy = {
		.enabled = true,
		.strength = strength,
		.rotation = rotation,
		.texture = texture,
	};
}

<*
 Enable KHR_materials_specular on a material.

 Fields left at their spec defaults are omitted from JSON. Skipped when the
 material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param factor : "Specular strength in [0, 1], default 1.0"
 @param texture : "Linear A specular factor texture, or NO_TEXTURE_REF"
 @param color_factor : "Linear RGB specular color factor, default { 1, 1, 1 }"
 @param color_texture : "sRGB RGB specular color texture, or NO_TEXTURE_REF"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require factor >= 0.0f && factor <= 1.0f : "Specular factor out of [0, 1]"
*>
fn void GltfBuilder.set_material_specular(
	&self, uint material,
	float factor = 1.0,
	WriteTextureRef texture = NO_TEXTURE_REF,
	Vec3 color_factor = { 1, 1, 1 },
	WriteTextureRef color_texture = NO_TEXTURE_REF
)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.specular.enabled = true;
	// Write color_factor before color_texture to avoid 4th-lane Vec3 spill.
	target.specular.color_factor = color_factor;
	target.specular.color_texture = color_texture;
	target.specular.factor = factor;
	target.specular.texture = texture;
}

<*
 Enable KHR_materials_transmission on a material.

 Fields left at their spec defaults are omitted from JSON. Skipped when the
 material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param factor : "Percentage of light transmitted in [0, 1], default 0.0"
 @param texture : "Linear R transmission texture, or NO_TEXTURE_REF"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require factor >= 0.0f && factor <= 1.0f : "Transmission factor out of [0, 1]"
*>
fn void GltfBuilder.set_material_transmission(
	&self, uint material,
	float factor = 0.0,
	WriteTextureRef texture = NO_TEXTURE_REF
)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.transmission = {
		.enabled = true,
		.factor = factor,
		.texture = texture,
	};
}

<*
 Enable KHR_materials_volume on a material.

 Fields left at their spec defaults are omitted from JSON. Skipped when the
 material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param thickness_factor : "Volume thickness in meters (>= 0), default 0.0"
 @param thickness_texture : "Linear G thickness texture, or NO_TEXTURE_REF"
 @param attenuation_distance : "Attenuation distance in meters (> 0); <= 0 means +infinity (omitted)"
 @param attenuation_color : "Linear RGB attenuation color, default { 1, 1, 1 }"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require thickness_factor >= 0.0f : "Volume thickness factor must be non-negative"
*>
fn void GltfBuilder.set_material_volume(
	&self, uint material,
	float thickness_factor = 0.0,
	WriteTextureRef thickness_texture = NO_TEXTURE_REF,
	float attenuation_distance = 0.0,
	Vec3 attenuation_color = { 1, 1, 1 }
)
{
	WriteMaterial* target = self.materials.get_ref(material);
	target.volume.enabled = true;
	// Write attenuation_color before thickness_texture to avoid 4th-lane Vec3 spill.
	target.volume.attenuation_color = attenuation_color;
	target.volume.thickness_texture = thickness_texture;
	target.volume.thickness_factor = thickness_factor;
	target.volume.attenuation_distance = attenuation_distance;
}

<*
 Set KHR_materials_dispersion on a material.

 Values <= 0.0 (the glTF default) omit the extension from the output. Skipped
 when the material also has KHR_materials_unlit enabled.

 @param material : "Index returned by add_material"
 @param dispersion : "Non-negative dispersion value (20 / Abbe number; 0.0 is default)"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require dispersion >= 0.0f : "Dispersion must be non-negative"
*>
fn void GltfBuilder.set_material_dispersion(&self, uint material, float dispersion)
{
	self.materials.get_ref(material).dispersion = dispersion;
}

// ---------------------------------------------------------------------------
// Emission predicates & JSON serialization
// ---------------------------------------------------------------------------

fn bool material_emits_emissive_strength(WriteMaterial* m) @private => m.force_emit_emissive_strength || m.emissive_strength != 1.0f;
fn bool material_emits_unlit(WriteMaterial* m) @private => m.unlit;
fn bool material_emits_ior(WriteMaterial* m) @private => !m.unlit && m.has_ior && m.ior != 1.5f;
fn bool material_emits_sheen(WriteMaterial* m) @private => !m.unlit && m.sheen.enabled;
fn bool material_emits_clearcoat(WriteMaterial* m) @private => !m.unlit && m.clearcoat.enabled;
fn bool material_emits_anisotropy(WriteMaterial* m) @private => !m.unlit && m.anisotropy.enabled;
fn bool material_emits_specular(WriteMaterial* m) @private => !m.unlit && m.specular.enabled;
fn bool material_emits_transmission(WriteMaterial* m) @private => !m.unlit && m.transmission.enabled;
fn bool material_emits_volume(WriteMaterial* m) @private => !m.unlit && m.volume.enabled;
fn bool material_emits_dispersion(WriteMaterial* m) @private => !m.unlit && math::is_finite(m.dispersion) && m.dispersion > 0.0f;

fn bool material_has_any_extension(WriteMaterial* m) @private
{
	return material_emits_emissive_strength(m)
		|| material_emits_unlit(m)
		|| material_emits_ior(m)
		|| material_emits_sheen(m)
		|| material_emits_clearcoat(m)
		|| material_emits_anisotropy(m)
		|| material_emits_specular(m)
		|| material_emits_transmission(m)
		|| material_emits_volume(m)
		|| material_emits_dispersion(m)
		|| m.layers >= 0;
}

fn bool tex_ref_transformed(WriteTextureRef ref) @private => ref.texture >= 0 && ref.is_transformed();

// Whether any emitted Khronos PBR extension texture carries a KHR_texture_transform.
fn bool any_pbr_ext_texture_transform(GltfBuilder* builder) @private
{
	foreach (&material : builder.materials)
	{
		if (material_emits_sheen(material))
		{
			if (tex_ref_transformed(material.sheen.color_texture)) return true;
			if (tex_ref_transformed(material.sheen.roughness_texture)) return true;
		}
		if (material_emits_clearcoat(material))
		{
			if (tex_ref_transformed(material.clearcoat.texture)) return true;
			if (tex_ref_transformed(material.clearcoat.roughness_texture)) return true;
			if (tex_ref_transformed(material.clearcoat.normal_texture)) return true;
		}
		if (material_emits_anisotropy(material))
		{
			if (tex_ref_transformed(material.anisotropy.texture)) return true;
		}
		if (material_emits_specular(material))
		{
			if (tex_ref_transformed(material.specular.color_texture)) return true;
			if (tex_ref_transformed(material.specular.texture)) return true;
		}
		if (material_emits_transmission(material))
		{
			if (tex_ref_transformed(material.transmission.texture)) return true;
		}
		if (material_emits_volume(material))
		{
			if (tex_ref_transformed(material.volume.thickness_texture)) return true;
		}
	}
	return false;
}

// Emit active Khronos PBR extensions into an already-open material "extensions"
// object. Returns true if at least one entry was written.
fn bool append_material_pbr_ext_json(DString* out, WriteMaterial* material) @private
{
	bool wrote = false;

	if (material_emits_emissive_strength(material))
	{
		append_json_string(out, EMISSIVE_STRENGTH_EXTENSION);
		out.append_string(`:{"emissiveStrength":`);
		append_json_float(out, material.emissive_strength);
		out.append_char('}');
		wrote = true;
	}

	if (material_emits_unlit(material))
	{
		if (wrote) out.append_char(',');
		append_json_string(out, MATERIALS_UNLIT_EXTENSION);
		out.append_string(`:{}`);
		wrote = true;
	}

	if (material_emits_ior(material))
	{
		if (wrote) out.append_char(',');
		append_json_string(out, MATERIALS_IOR_EXTENSION);
		out.append_string(`:{"ior":`);
		append_json_float(out, material.ior);
		out.append_char('}');
		wrote = true;
	}

	if (material_emits_sheen(material))
	{
		if (wrote) out.append_char(',');
		append_material_sheen_json(out, &material.sheen);
		wrote = true;
	}

	if (material_emits_clearcoat(material))
	{
		if (wrote) out.append_char(',');
		append_material_clearcoat_json(out, &material.clearcoat);
		wrote = true;
	}

	if (material_emits_anisotropy(material))
	{
		if (wrote) out.append_char(',');
		append_material_anisotropy_json(out, &material.anisotropy);
		wrote = true;
	}

	if (material_emits_specular(material))
	{
		if (wrote) out.append_char(',');
		append_material_specular_json(out, &material.specular);
		wrote = true;
	}

	if (material_emits_transmission(material))
	{
		if (wrote) out.append_char(',');
		append_material_transmission_json(out, &material.transmission);
		wrote = true;
	}

	if (material_emits_volume(material))
	{
		if (wrote) out.append_char(',');
		append_material_volume_json(out, &material.volume);
		wrote = true;
	}

	if (material_emits_dispersion(material))
	{
		if (wrote) out.append_char(',');
		append_json_string(out, MATERIALS_DISPERSION_EXTENSION);
		out.append_string(`:{"dispersion":`);
		append_json_float(out, material.dispersion);
		out.append_char('}');
		wrote = true;
	}

	return wrote;
}

fn bool is_non_white(Vec3 value) @private => value.x != 1.0f || value.y != 1.0f || value.z != 1.0f;

fn void append_material_sheen_json(DString* out, WriteMaterialSheen* sheen) @private
{
	append_json_string(out, MATERIALS_SHEEN_EXTENSION);
	out.append_string(`:{`);
	bool wrote = false;

	if (is_nonzero(sheen.color_factor))
	{
		out.append_string(`"sheenColorFactor":`);
		append_json_vec3(out, sheen.color_factor);
		wrote = true;
	}
	if (sheen.color_texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"sheenColorTexture":`);
		append_texture_ref_json(out, sheen.color_texture);
		wrote = true;
	}
	if (sheen.roughness_factor != 0.0f)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"sheenRoughnessFactor":`);
		append_json_float(out, sheen.roughness_factor);
		wrote = true;
	}
	if (sheen.roughness_texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"sheenRoughnessTexture":`);
		append_texture_ref_json(out, sheen.roughness_texture);
	}

	out.append_char('}');
}

fn void append_material_clearcoat_json(DString* out, WriteMaterialClearcoat* clearcoat) @private
{
	append_json_string(out, MATERIALS_CLEARCOAT_EXTENSION);
	out.append_string(`:{`);
	bool wrote = false;

	if (clearcoat.factor != 0.0f)
	{
		out.append_string(`"clearcoatFactor":`);
		append_json_float(out, clearcoat.factor);
		wrote = true;
	}
	if (clearcoat.texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"clearcoatTexture":`);
		append_texture_ref_json(out, clearcoat.texture);
		wrote = true;
	}
	if (clearcoat.roughness_factor != 0.0f)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"clearcoatRoughnessFactor":`);
		append_json_float(out, clearcoat.roughness_factor);
		wrote = true;
	}
	if (clearcoat.roughness_texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"clearcoatRoughnessTexture":`);
		append_texture_ref_json(out, clearcoat.roughness_texture);
		wrote = true;
	}
	if (clearcoat.normal_texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"clearcoatNormalTexture":`);
		append_texture_ref_json(out, clearcoat.normal_texture, clearcoat.normal_scale, "scale", 1.0f);
	}

	out.append_char('}');
}

fn void append_material_anisotropy_json(DString* out, WriteMaterialAnisotropy* anisotropy) @private
{
	append_json_string(out, MATERIALS_ANISOTROPY_EXTENSION);
	out.append_string(`:{`);
	bool wrote = false;

	if (anisotropy.strength != 0.0f)
	{
		out.append_string(`"anisotropyStrength":`);
		append_json_float(out, anisotropy.strength);
		wrote = true;
	}
	if (anisotropy.rotation != 0.0f)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"anisotropyRotation":`);
		append_json_float(out, anisotropy.rotation);
		wrote = true;
	}
	if (anisotropy.texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"anisotropyTexture":`);
		append_texture_ref_json(out, anisotropy.texture);
	}

	out.append_char('}');
}

fn void append_material_specular_json(DString* out, WriteMaterialSpecular* specular) @private
{
	append_json_string(out, MATERIALS_SPECULAR_EXTENSION);
	out.append_string(`:{`);
	bool wrote = false;

	if (specular.factor != 1.0f)
	{
		out.append_string(`"specularFactor":`);
		append_json_float(out, specular.factor);
		wrote = true;
	}
	if (specular.texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"specularTexture":`);
		append_texture_ref_json(out, specular.texture);
		wrote = true;
	}
	if (is_non_white(specular.color_factor))
	{
		if (wrote) out.append_char(',');
		out.append_string(`"specularColorFactor":`);
		append_json_vec3(out, specular.color_factor);
		wrote = true;
	}
	if (specular.color_texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"specularColorTexture":`);
		append_texture_ref_json(out, specular.color_texture);
	}

	out.append_char('}');
}

fn void append_material_transmission_json(DString* out, WriteMaterialTransmission* transmission) @private
{
	append_json_string(out, MATERIALS_TRANSMISSION_EXTENSION);
	out.append_string(`:{`);
	bool wrote = false;

	if (transmission.factor != 0.0f)
	{
		out.append_string(`"transmissionFactor":`);
		append_json_float(out, transmission.factor);
		wrote = true;
	}
	if (transmission.texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"transmissionTexture":`);
		append_texture_ref_json(out, transmission.texture);
	}

	out.append_char('}');
}

fn void append_material_volume_json(DString* out, WriteMaterialVolume* volume) @private
{
	append_json_string(out, MATERIALS_VOLUME_EXTENSION);
	out.append_string(`:{`);
	bool wrote = false;

	if (volume.thickness_factor != 0.0f)
	{
		out.append_string(`"thicknessFactor":`);
		append_json_float(out, volume.thickness_factor);
		wrote = true;
	}
	if (volume.thickness_texture.texture >= 0)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"thicknessTexture":`);
		append_texture_ref_json(out, volume.thickness_texture);
		wrote = true;
	}
	if (math::is_finite(volume.attenuation_distance) && volume.attenuation_distance > 0.0f)
	{
		if (wrote) out.append_char(',');
		out.append_string(`"attenuationDistance":`);
		append_json_float(out, volume.attenuation_distance);
		wrote = true;
	}
	if (is_non_white(volume.attenuation_color))
	{
		if (wrote) out.append_char(',');
		out.append_string(`"attenuationColor":`);
		append_json_vec3(out, volume.attenuation_color);
	}

	out.append_char('}');
}
