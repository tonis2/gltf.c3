<*
 Khronos glTF 2.0 PBR material extensions: read and write support.

 Covers KHR_materials_emissive_strength, KHR_materials_sheen,
 KHR_materials_clearcoat, KHR_materials_ior, and KHR_materials_unlit.
*>
module gltf;

import std::collections::object;
import std::math::vector;

<* Extension name for KHR_materials_sheen. *>
const MATERIALS_SHEEN_EXTENSION     = "KHR_materials_sheen";
<* Extension name for KHR_materials_clearcoat. *>
const MATERIALS_CLEARCOAT_EXTENSION = "KHR_materials_clearcoat";
<* Extension name for KHR_materials_ior. *>
const MATERIALS_IOR_EXTENSION       = "KHR_materials_ior";
<* Extension name for KHR_materials_unlit. *>
const MATERIALS_UNLIT_EXTENSION     = "KHR_materials_unlit";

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

<* Return true when KHR_materials_sheen is present on the material. *>
fn bool Material.has_sheen(self) => self.sheen.present;

<* Return true when KHR_materials_clearcoat is present on the material. *>
fn bool Material.has_clearcoat(self) => self.clearcoat.present;

<* Return true when KHR_materials_unlit is present on the material. *>
fn bool Material.is_unlit(self) => self.unlit;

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
		self.present = true;

		Vec3 color = { 0, 0, 0 };
		if (try cf = ext.get("sheenColorFactor") && cf.is_array() && cf.array.len() >= 3)
		{
			Object* c0 = cf.get_at(0);
			Object* c1 = cf.get_at(1);
			Object* c2 = cf.get_at(2);
			if (is_json_number(c0) && is_json_number(c1) && is_json_number(c2))
			{
				color = { (float)@num(c0), (float)@num(c1), (float)@num(c2) };
			}
		}
		// Write color_factor before color_texture: Vec3 SIMD stores can touch
		// the 4th lane, so writing color_texture afterward preserves its fields.
		self.color_factor = color;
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
	};
}

// Parse KHR_materials_ior, KHR_materials_unlit, KHR_materials_sheen, and
// KHR_materials_clearcoat on a Material. Called from Material.from_json.
fn void parse_material_pbr_extensions(Material* self, Object* material_json, Gltf* data) @private
{
	self.has_ior = false;
	self.ior = 1.5f;
	self.unlit = false;

	@when_extended(material_json, MATERIALS_IOR_EXTENSION ; Object* ext)
	{
		self.has_ior = true;
		if (try val = ext.get("ior") && is_json_number(val))
		{
			self.ior = (float)@num(val);
		}
	};

	@when_extended(material_json, MATERIALS_UNLIT_EXTENSION ; Object* ext)
	{
		self.unlit = true;
	};

	self.sheen.from_json(material_json, data);
	self.clearcoat.from_json(material_json, data);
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

<*
 Set KHR_materials_emissive_strength on a material.

 Values equal to 1.0 (the glTF default) omit the extension from the output.

 @param material : "Index returned by add_material"
 @param strength : "Non-negative multiplier for emissiveFactor (1.0 is default)"
 @require (sz)material < self.materials.len() : "Material index out of bounds"
 @require strength >= 0.0f : "Emissive strength must be non-negative"
*>
fn void GltfBuilder.set_material_emissive_strength(&self, uint material, float strength)
{
	self.materials.get_ref(material).emissive_strength = strength;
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
 KHR_materials_clearcoat, and KHR_materials_ior during serialization.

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

// ---------------------------------------------------------------------------
// Emission predicates & JSON serialization
// ---------------------------------------------------------------------------

fn bool material_emits_emissive_strength(WriteMaterial* m) @private => m.emissive_strength != 1.0f;
fn bool material_emits_unlit(WriteMaterial* m) @private => m.unlit;
fn bool material_emits_ior(WriteMaterial* m) @private => !m.unlit && m.has_ior && m.ior != 1.5f;
fn bool material_emits_sheen(WriteMaterial* m) @private => !m.unlit && m.sheen.enabled;
fn bool material_emits_clearcoat(WriteMaterial* m) @private => !m.unlit && m.clearcoat.enabled;

fn bool material_has_any_extension(WriteMaterial* m) @private
{
	return material_emits_emissive_strength(m)
		|| material_emits_unlit(m)
		|| material_emits_ior(m)
		|| material_emits_sheen(m)
		|| material_emits_clearcoat(m)
		|| m.layers >= 0;
}

// Whether any emitted sheen or clearcoat texture carries a KHR_texture_transform.
fn bool any_pbr_ext_texture_transform(GltfBuilder* builder) @private
{
	foreach (&material : builder.materials)
	{
		if (material_emits_sheen(material))
		{
			if (material.sheen.color_texture.texture >= 0
				&& material.sheen.color_texture.is_transformed()) return true;
			if (material.sheen.roughness_texture.texture >= 0
				&& material.sheen.roughness_texture.is_transformed()) return true;
		}
		if (material_emits_clearcoat(material))
		{
			if (material.clearcoat.texture.texture >= 0
				&& material.clearcoat.texture.is_transformed()) return true;
			if (material.clearcoat.roughness_texture.texture >= 0
				&& material.clearcoat.roughness_texture.is_transformed()) return true;
			if (material.clearcoat.normal_texture.texture >= 0
				&& material.clearcoat.normal_texture.is_transformed()) return true;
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

	return wrote;
}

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
