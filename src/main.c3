module gltf;

import std::time;
import std::collections::object;
import std::io;
import std::core::string;
import std::math::matrix;
import std::math::vector;
import std::math;

import std::collections::list;
import std::encoding::json;
import std::encoding::base64;
import std::collections::map;

alias SkinList = List{Skin};
alias AttributeMap = HashMap{String, sz};
alias Materials = List{Material};
alias NodeList = List{Node};

<*
 A number out of parsed JSON, whatever the parser typed it. A number written
 without a decimal point — `"scale": [1, 1, 1]`, an accessor index — parses as
 an integer, and reading `.f` off one reinterprets the integer bits as a
 double: 1 becomes 5e-324, which a float cast then flushes to zero. Every
 numeric read out of a parsed document must come through here.
*>
macro double @num(Object* o) => o.is_int() ? (double)o.i : o.f;

const PUNCTUAL_LIGHT_EXTENSION      = "KHR_lights_punctual";
const AREA_LIGHT_EXTENSION          = "CUSTOM_lights_area";
const NODE_VISIBILITY_EXTENSION     = "KHR_node_visibility";
const TEXTURE_TRANSFORM_EXTENSION   = "KHR_texture_transform";
const TEXTURE_BASISU_EXTENSION      = "KHR_texture_basisu";
const ANIMATION_POINTER_EXTENSION   = "KHR_animation_pointer";
const EMISSIVE_STRENGTH_EXTENSION   = "KHR_materials_emissive_strength";
const MESH_GPU_INSTANCING_EXTENSION = "EXT_mesh_gpu_instancing";
const TEXTURE_KTX2_EXTENSION        = "CUSTOM_texture_ktx2";
const IMPLICIT_SHAPES_EXTENSION     = "KHR_implicit_shapes";
const RIGID_BODIES_EXTENSION        = "KHR_physics_rigid_bodies";
const PHYSICS_NAVIGATION_EXTENSION  = "CUSTOM_physics_navigation";

enum Targets
{
	ARRAY_BUFFER,
	ELEMENT_ARRAY_BUFFER
}

enum ImageType
{
	IMAGE_JPEG,
	IMAGE_PNG,
	IMAGE_BMP,
	IMAGE_GIF,
	// KHR_texture_basisu: a KTX2 container (ETC1S/BasisLZ, UASTC or plain BCn).
	IMAGE_KTX2,
}

enum AlphaMode
{
	OPAQUE,
	BLEND,
	MASK,
	CUTOFF
}

enum Interpolation
{
	LINEAR,
	STEP,
	CUBICSPLINE,
}

enum AnimationProperty
{
	TRANSLATION,
	ROTATION,
	SCALE,
	WEIGHTS,
	POINTER
}

enum PointerCategory
{
	NODE,
	MATERIAL,
	CAMERA,
	LIGHT,
	TEXTURE_TRANSFORM,
	CUSTOM,
}

enum LightType : uint
{
	DIRECTIONAL,
	POINT,
	SPOT,
}

enum CameraType : uint
{
	PERSPECTIVE,
	ORTHOGRAPHIC,
}

enum ResourceType
{
	ENCODED_BIN,
	ENCODED_BASE64,
	EXTERNAL_BIN,
}

enum AccessorType
{
	SCALAR,
	VEC2,
	VEC3,
	VEC4,
	MAT2,
	MAT3,
	MAT4
}

enum Mode
{
	POINTS,
	LINES,
	LINE_LOOP,
	LINE_STRIP,
	TRIANGLES,
	TRIANGLE_STRIP,
	TRIANGLE_FAN
}

enum DataType
{
	ICHAR,
	CHAR,
	SHORT,
	USHORT,
	UINT,
	FLOAT,
}

enum WrapMode
{
	CLAMP_TO_EDGE,
	MIRRORED_REPEAT,
	REPEAT,
}

enum MagFilter
{
	NEAREST,
	LINEAR,
}

enum MinFilter
{
	NEAREST,
	LINEAR,
	NEAREST_MIPMAP_NEAREST,
	LINEAR_MIPMAP_NEAREST,
	NEAREST_MIPMAP_LINEAR,
	LINEAR_MIPMAP_LINEAR,
}

faultdef FILE_NOT_FOUND, FILE_NOT_READABLE, JSON_PARSE_FAILED, UNSUPPORTED_GLTF_VERSION, NO_BUFFER_VIEW, NO_BUFFER, BROKEN_BUFFER, KEY_NOT_FOUND, BUFFER_NOT_LOADED, IMAGE_NOT_LOADED;

struct ParseResult
{
	Gltf gltf;
	bool is_glb;
	sz glb_binary_offset;
	sz glb_binary_length;
}

struct Gltf
{
	String name;
	NodeList nodes;
	List{Scene} scenes;
	List{Mesh} meshes;
	List{Buffer} buffers;
	List{BufferView} bufferViews;
	List{Image} images;
	List{Accessor} accessors;
	List{Camera} cameras;
	List{Sampler} samplers;
	List{Texture} textures;
	List{Animation} animations;
	List{Light} lights;
	List{AreaLight} area_lights;
	List{String} extensions;

	// The file's own `extras`, the glTF slot for whatever the authoring tool
	// wanted to say about the asset as a whole: its string values, and the whole
	// object as JSON text, "" when there is none. See `read_extras`.
	HashMap{String, String} extras;
	String extras_json;

	Materials materials;
	SkinList skins;

	List{Shape} shapes;
	List{PhysicsJoint} physics_joints;
	List{PhysicsMaterial} physics_materials;
	List{CollisionFilter} collision_filters;
	List{Collider} colliders;
	List{Motion} motions;
	// Cell payloads stay accessors, so a GltfStream loads them with the rest.
	List{NavigationProfile} navigation_profiles;
	// glTF 2.1 external/packaged asset references (`files` array).
	List{ExternalFile} files;
}

<*
 One entry in glTF 2.1's top-level `files` array: an external glTF/GLB by `uri`
 (optionally with a `#id` fragment naming a node inside a pack), or a packaged
 GLB stored in `buffer_view`.
*>
struct ExternalFile
{
	String name;
	String uri;
	int buffer_view;
	String mime_type;
}

struct PointerTarget
{
	PointerCategory category;
	uint index;
	String property;
	AccessorType type;
	String raw;
}

struct Scene
{
	String name;
	List{uint} nodes;
}

struct Node
{
	int mesh;
	int camera;
	int skin;
	int light;
	int area_light;
	// Index into Gltf.files for a glTF 2.1 external asset reference, or -1.
	int file;

	int collider;
	int motion;

	int joint;
	int connected_node;
	bool enable_collision;
	bool visible;

	uint index;

	Quaternionf rotation;
	Matrix4f matrix;
	Vec3 scale;
	Vec3 translation;
	List{uint} children;
	List{float} weights;
	// The node's `extras` (Blender's custom properties), as `Gltf.extras` holds
	// the file's: the string values, and the whole object as JSON text.
	HashMap{String, String} extras;
	String extras_json;

	Node* parent;
	String name;
	String uid;
	AttributeMap attributes;
}

struct Primitive
{
	AttributeMap attributes;
	List{AttributeMap} targets;
}

struct Mesh
{
	String name;
	sz scene;
	bool convex_hull;
	List{Primitive} primitives;
	List{float} weights;
}

struct Animation
{
	String name;
	float max_time;
	float min_time;
	List{AnimationSampler} samplers;
	List{Channel} channels;
}

struct AnimationSampler
{
	uint input;
	uint output;
	Interpolation interpolation;
}

struct Channel
{
	uint sampler;
	struct target
	{
		uint node;
		AnimationProperty path;
		String pointer;
	}
}

struct Skin
{
	String name;
	uint inverseBindAccessor;
	uint skeleton;
	List{uint} joints;
}

struct TextureInfo
{
	inline Texture texture;
	float rotation;
	Vec2 offset;
	Vec2 scale;
}

struct Material
{
	// Owned by the document, like a node's name.
	String name;
	bool doubleSided;
	AlphaMode alphaMode;
	float alphaCutOff;
	float emissiveStrength;
	float metallicFactor;
	float roughnessFactor;
	Vec4 emissiveFactor;
	Vec4 baseColorFactor;

	TextureInfo normalTexture;
	TextureInfo occlusionTexture;
	TextureInfo emissiveTexture;
	TextureInfo baseColorTexture;
	TextureInfo metallicRoughnessTexture;

	// Khronos PBR material extensions — see materials_pbr_ext.c3.
	bool has_ior;
	float ior;
	bool unlit;
	MaterialSheen sheen;
	MaterialClearcoat clearcoat;
	MaterialAnisotropy anisotropy;
	MaterialSpecular specular;
	MaterialTransmission transmission;
	MaterialVolume volume;
	bool has_dispersion;
	float dispersion;

	// CUSTOM_materials_layers extension — see materials_layers.c3.
	MaterialLayers layers_ext;
}

struct Texture
{
	int sampler;
	int source;
}

struct Sampler
{
	MagFilter magFilter;
	MinFilter minFilter;
	WrapMode wrap_s;
	WrapMode wrap_t;
}

struct Camera
{
	String name;
	CameraType type;
	union
	{
		struct perspective
		{
			float aspectRatio;
			float yfov;
			float zfar;
			float znear;
		}
		struct orthographic
		{
			float xmag;
			float ymag;
			float zfar;
			float znear;
		}
	}
}

struct Accessor
{
	uint view;
	sz offset;
	uint count;
	bool normalize;
	Mode mode;
	DataType data_type;
	AccessorType type;
	Vec4 min;
	Vec4 max;
}

struct BufferView
{
	uint buffer;
	sz byteLength;
	sz offset;
	uint byteStride;
	Targets target;
}

struct Buffer
{
	String uri;
	uint size;
	ResourceType type;
	sz source_offset;
}

struct Image
{
	// Owned by the document, like a node's name.
	String name;
	int view;
	char[] uri;
	ImageType mimeType;
	ResourceType type;
}

struct Light @align(64)
{
	// Use individual floats to ensure packed layout (no SIMD alignment)
	float[3] position;
	float[3] color;
	LightType type;
	float intensity;
	float range;
	float inner_cone_angle;
	float outer_cone_angle;
}

enum AreaLightShape { SQUARE, RECTANGLE, DISK, ELLIPSE }

struct AreaLight
{
	String name;
	AreaLightShape shape;
	float[3] color;
	float power_watts;
	float width;
	float height;
	float spread;
	float range;
}

struct AnimationValue
{
	float time;
	Vec4 value;
}

// Parsing JSON to structs
fn void Scene.from_json(&self, Object* json, Allocator allocator)
{
	self.nodes.init(allocator);
	String? name = json.get_string("name");
	Object*? nodes = json.get("nodes");
	if (try name) self.name = name.copy(mem);
	if (try nodes) foreach (node : nodes.array) self.nodes.push((uint)@num(node));
}

fn void Scene.free(self)
{
	self.nodes.free();
	self.name.free(mem);
}

<*
 Read a glTF `extras` object into a string map, and answer with the whole object
 as JSON text.

 glTF allows any JSON under `extras`. The map keeps the string values, which is
 what most readers want; the text keeps every value — bools, numbers, null,
 arrays and nested objects — for a reader that wants those. The text is
 re-serialised from the parse, so its key order is not the file's.

 An `extras` that is not an object is dropped: the spec asks for an object, and
 every reader of these looks keys up.

 @param out : `An initialised map; untouched when the object carries no extras.`
 @return `The object as JSON text on the heap, or "" when there is none.`
*>
fn String read_extras(HashMap{String, String}* out, Object* json) @local
{
	Object*? extras = json.get("extras");
	if (catch extras) return "";
	if (!extras.is_map()) return "";

	extras.map.@each(; String key, Object* value)
	{
		if (value.is_string())
		{
			out.set(key, value.s.copy(mem));
		}
	};

	@pool()
	{
		DString text;
		text.tinit(64);
		append_json_value(&text, extras);
		return text.copy_str(mem);
	};
}

<*
 Release a map filled by `read_extras`, its values included.

 The keys are the map's own copies and go with `HashMap.free`; only the values
 were allocated here. See `read_extras`.
*>
fn void HashMap{String, String}.release(&self)
{
	self.@each(; String key, String value) { value.free(mem); };
	self.free();
}

fn void Node.from_json(&self, Object* json, Gltf* content, Allocator allocator)
{
	self.children.init(allocator);
	self.weights.init(allocator);
	self.extras.init(allocator);
	self.attributes.init(allocator);

	self.mesh = json.get_int("mesh") ?? -1;
	self.camera = json.get_int("camera") ?? -1;
	self.skin = json.get_int("skin") ?? -1;
	self.file = json.get_int("file") ?? -1;
	self.light = -1;
	self.area_light = -1;
	self.joint = -1;
	self.motion = -1;
	self.collider = -1;
	self.visible = true;
	self.index = (uint)content.nodes.len();

	self.rotation = { 0, 0, 0, 1 };
	self.scale = { 1.0, 1.0, 1.0 };
	self.translation = { 0, 0, 0 };
	self.matrix = matrix::IDENTITY4;

	String? name = json.get_string("name");
	// Parse node transforms
	Object*? rotation = json.get("rotation");
	Object*? scale = json.get("scale");
	Object*? translation = json.get("translation");
	Object*? matrix = json.get("matrix");
	Object*? children = json.get("children");

	// The node's own morph weights, overriding the mesh's. Declared and freed here
	// since `Node` was written and never actually read, which made every reader of
	// this library see a copy wearing the shape's defaults instead of its own.
	Object*? weights = json.get("weights");
	if (try weights)
	{
		foreach (weight : weights.array) self.weights.push((float)@num(weight));
	}

	self.extras_json = read_extras(&self.extras, json);

	@when_extended(json, PUNCTUAL_LIGHT_EXTENSION ; Object* extension)
	{
		self.light = extension.get_int("light")!!;
	};
	@when_extended(json, AREA_LIGHT_EXTENSION ; Object* extension)
	{
		self.area_light = extension.get_int("light")!!;
	};

	@when_extended(json, NODE_VISIBILITY_EXTENSION ; Object* extension)
	{
		self.visible = extension.get_bool("visible") ?? true;
	};

	@when_extended(json, MESH_GPU_INSTANCING_EXTENSION ; Object* extension)
	{
		Object*? attributes = extension.get("attributes");
		if (try attributes)
		{
			attributes.map.@each(; String key, Object* value)
			{
				self.attributes.set(key, (uint)@num(value));
			};
		}
	};

	@when_extended(json, RIGID_BODIES_EXTENSION ; Object* extension)
	{
		Object*? motion = extension.get("motion");
		Object*? collider = extension.get("collider");
		Object*? trigger = extension.get("trigger");
		Object*? joint = extension.get("joint");

		if (try collider)
		{
			self.collider = (int)content.colliders.len();
			Collider collider_data = (Collider) { }.from_json(collider, allocator: allocator);
			collider_data.base_node = (int)self.index;

			if (!collider_data.has_shape() && !collider_data.has_mesh()
				&& !collider_data.has_node())
			{
				collider_data.mesh = self.mesh;
			}
			assert (collider_data.has_shape() || collider_data.has_mesh()
				|| collider_data.has_node(),
				"Collider must have a shape, mesh or node containing its geometry");

			content.colliders.push(collider_data);
		}

		if (try trigger)
		{
			self.collider = (int)content.colliders.len();
			Collider trigger_data = (Collider) { }.from_json(trigger, is_trigger: true, allocator: allocator);
			trigger_data.base_node = (int)self.index;

			if (!trigger_data.has_shape() && !trigger_data.has_mesh()
				&& !trigger_data.has_node())
			{
				trigger_data.mesh = self.mesh;
			}

			content.colliders.push(trigger_data);
		}

		if (try motion)
		{
			self.motion = (int)content.motions.len();
			content.motions.push((Motion) { }.from_json(motion));
		}

		if (try joint)
		{
			self.joint = joint.get_int("joint") ?? -1;
			self.connected_node = joint.get_int("connectedNode") ?? -1;
			self.enable_collision = joint.get_bool("enableCollision") ?? false;
		}
	};

	if (try name) self.name = name.copy(mem);
	if (try uid = json.get_string("uid")) self.uid = uid.copy(mem);

	if (try rotation)
	{
		self.rotation = {
			(float)@num(rotation.get_at(0)),
			(float)@num(rotation.get_at(1)),
			(float)@num(rotation.get_at(2)),
			(float)@num(rotation.get_at(3))
		};
	}

	if (try scale)
	{
		self.scale = { (float)@num(scale.get_at(0)), (float)@num(scale.get_at(1)), (float)@num(scale.get_at(2)) };
		assert (self.scale.x > 0 && self.scale.y > 0
			&& self.scale.z > 0 , "Don't use negative scale value, it can break stuff at %s %s" , self.scale, self.name);
	}

	if (try translation)
	{
		float x = (float)@num(translation.get_at(0));
		float y = (float)@num(translation.get_at(1));
		float z = (float)@num(translation.get_at(2));
		self.translation = { x, y, z };
	}

	if (try matrix)
	{
		foreach (index, value : matrix.array) self.matrix.m[index] = (float)@num(value);
	}

	if (try children)
	{
		foreach (node : children.array) self.children.push((uint)@num(node));
	}
}

fn bool Node.has_mesh(self) => self.mesh != -1;
fn bool Node.has_skin(self) => self.skin != -1;
fn bool Node.has_camera(self) => self.camera != -1;
fn bool Node.has_light(self) => self.light != -1;
fn bool Node.has_motion(self) => self.motion != -1;
fn bool Node.has_collider(self) => self.collider != -1;
fn bool Node.has_joint(self) => self.joint != -1;
fn bool Node.has_file(self) => self.file != -1;

fn void Node.free(&self)
{
	self.children.free();
	self.weights.free();
	self.name.free(mem);
	self.uid.free(mem);
	self.attributes.free();
	self.extras.release();
	if (self.extras_json.len > 0) self.extras_json.free(mem);
}

fn void ExternalFile.from_json(&self, Object* json)
{
	self.buffer_view = json.get_int("bufferView") ?? -1;
	if (try name = json.get_string("name")) self.name = name.copy(mem);
	if (try uri = json.get_string("uri")) self.uri = uri.copy(mem);
	if (try mime = json.get_string("mimeType")) self.mime_type = mime.copy(mem);
}

fn void ExternalFile.free(&self)
{
	self.name.free(mem);
	self.uri.free(mem);
	self.mime_type.free(mem);
}

fn void Mesh.from_json(&self, Object* json, Allocator allocator)
{
	self.primitives.init(allocator);
	self.weights.init(allocator);

	String? name = json.get_string("name");
	Object*? primitives = json.get("primitives");
	Object*? weights = json.get("weights");

	if (try name) self.name = name.copy(mem);
	if (try weights)
	{
		foreach (weight : weights.array) self.weights.push((float)@num(weight));
	}

	if (try primitives)
	{
		foreach (primitive : primitives.array)
		{
			Primitive data;
			data.attributes.init(allocator);
			data.targets.init(allocator);

			Object*? attributes = primitive.get("attributes");
			Object*? targets = primitive.get("targets");

			int? indices = primitive.get_int("indices");
			int? material = primitive.get_int("material");
			int? mode = primitive.get_int("mode");

			if (try indices) data.attributes["indices"] = indices;
			if (try material) data.attributes["material"] = material;
			if (try mode) data.attributes["mode"] = mode;

			if (try attributes)
			{
				attributes.map.@each(; String key, Object* val)
				{
					data.attributes[key] = (sz)@num(val);
				};
			}

			if (try targets)
			{
				foreach (target : targets.array)
				{
					AttributeMap target_attibutes;
					target_attibutes.init(allocator);
					target.map.@each(; String key, Object* val)
					{
						target_attibutes[key] = (sz)@num(val);
					};
					data.targets.push(target_attibutes);
				}
			}

			self.primitives.push(data);
		}
	}
}

fn void Primitive.free(&self)
{
	self.attributes.free();
	foreach (target : self.targets) target.free();
	self.targets.free();
}

fn void Mesh.free(&self)
{
	foreach (primitive : self.primitives) primitive.free();
	self.primitives.free();
	self.name.free(mem);
	self.weights.free();
}

fn void BufferView.from_json(&self, Object* json)
{
	int? buffer = json.get_int("buffer");
	int? byteLength = json.get_int("byteLength");
	int? offset = json.get_int("byteOffset");
	int? target = json.get_int("target");
	int? stride = json.get_int("byteStride");

	if (try buffer) self.buffer = (uint)buffer;
	if (try stride) self.byteStride = (uint)stride;
	if (try byteLength) self.byteLength = (uint)byteLength;
	if (try offset) self.offset = (uint)offset;
	if (try target)
	{
		switch (target)
		{
			case 34962:
				{
					self.target = ARRAY_BUFFER;
				}
			case 34963:
				{
					self.target = ELEMENT_ARRAY_BUFFER;
				}
		}
	}
}

fn void Accessor.from_json(&self, Object* json)
{
	int? bufferView = json.get_int("bufferView");
	int? count = json.get_int("count");
	sz? offset = json.get_int("byteOffset");
	int? mode = json.get_int("mode");
	int? dataType = json.get_int("componentType");
	String? objectType = json.get_string("type");
	Object*? normalize = json.get("normalized");
	if (catch normalize) normalize = json.get("normalize");
	Object*? min = json.get("min");
	Object*? max = json.get("max");

	if (try count) self.count = (uint)count;
	if (try offset) self.offset = (uint)offset;
	if (try normalize) self.normalize = normalize.b;
	if (try bufferView) self.view = (uint)bufferView;
	if (try mode)
	{
		switch (mode)
		{
			case 0:
				self.mode = POINTS;
			case 1:
				self.mode = LINES;
			case 2:
				self.mode = LINE_LOOP;
			case 3:
				self.mode = LINE_STRIP;
			case 4:
				self.mode = TRIANGLES;
			case 5:
				self.mode = TRIANGLE_STRIP;
			case 6:
				self.mode = TRIANGLE_FAN;
		}
	}

	if (try dataType)
	{
		switch (dataType)
		{
			case 5120:
				self.data_type = DataType.ICHAR;
			case 5121:
				self.data_type = DataType.CHAR;
			case 5122:
				self.data_type = DataType.SHORT;
			case 5123:
				self.data_type = DataType.USHORT;
			case 5125:
				self.data_type = DataType.UINT;
			case 5126:
				self.data_type = DataType.FLOAT;
		}

		if (try objectType)
		{
			switch (objectType)
			{
				case "SCALAR":
					self.type = SCALAR;
				case "VEC2":
					self.type = VEC2;
				case "VEC3":
					self.type = VEC3;
				case "VEC4":
					self.type = VEC4;
				case "MAT2":
					self.type = MAT2;
				case "MAT3":
					self.type = MAT3;
				case "MAT4":
					self.type = MAT4;
			}
		}

		if (try max)
		{
			foreach (i, value : max.array) self.max[i] = (float)@num(value);
		}

		if (try min)
		{
			foreach (i, value : min.array) self.min[i] = (float)@num(value);
		}
	}
}

fn void? Image.from_json(&self, Object* json)
{
	int? bufferView = json.get_int("bufferView");
	String? name = json.get_string("name");
	String? mimeType = json.get_string("mimeType");
	String? uri = json.get_string("uri");

	self.name = {};
	self.view = -1;
	self.uri = {};

	if (try bufferView) self.view = (uint)bufferView;
	// Copied: the JSON it is read from is freed once the document is parsed.
	if (try name) self.name = name.copy(mem);
	if (try mimeType)
	{
		switch (mimeType)
		{
			case "image/jpeg":
				self.mimeType = IMAGE_JPEG;
			case "image/png":
				self.mimeType = IMAGE_PNG;
			case "image/bmp":
				self.mimeType = IMAGE_BMP;
			case "image/ktx2":
				self.mimeType = IMAGE_KTX2;
		}
	}

	if (try uri)
	{
		String data_string = (String)uri;
		sz? offset = data_string.index_of_char(';');
		self.type = ENCODED_BIN;

		// Detect image type from base64 data URI, but defer decoding
		if (try offset)
		{
			switch (uri[0..offset])
			{
				case "data:image/jpeg":
					self.mimeType = IMAGE_JPEG;
				case "data:image/png":
					self.mimeType = IMAGE_PNG;
				case "data:image/bmp":
					self.mimeType = IMAGE_BMP;
				case "data:image/ktx2":
					self.mimeType = IMAGE_KTX2;
			}
			self.type = ENCODED_BASE64;
			self.uri = uri.copy(mem);
		}
		else
		{
			self.type = EXTERNAL_BIN;
			self.uri = uri.copy(mem);
		}
	}
}

fn bool Image.hasView(self)
{
	return self.view > 0;
}

fn void Image.free(&self)
{
	mem::free(self.uri);
	self.name.free(mem);
}

fn void? Buffer.from_json(&self, Object* json)
{
	int? size = json.get_int("byteLength");
	String? uri = json.get_string("uri");
	String? data = json.get_string("data");
	String? name = json.get_string("name");
	self.type = ENCODED_BIN;

	if (try size)
	{
		self.size = (uint)size;
	}

	if (try uri)
	{
		self.uri = uri.copy(mem);
		if (uri.ends_with(".bin"))
		{
			self.type = EXTERNAL_BIN;
		}
		else
		{
			self.type = ENCODED_BASE64;
		}
	}
}

fn void Buffer.free(&self)
{
	mem::free(self.uri);
}

fn void Camera.from_json(&self, Object* json)
{
	String? cameraType = json.get_string("type");
	String? name = json.get_string("name");

	if (try name) self.name = name;
	if (try cameraType)
	{
		if (cameraType == "perspective")
		{
			self.type = PERSPECTIVE;
			Object*? perspective = json.get("perspective");
			if (try perspective)
			{
				float? aspectRatio = (float)perspective.get_float("aspectRatio");
				float? yfov = (float)perspective.get_float("yfov");
				float? zfar = (float)perspective.get_float("zfar");
				float? znear = (float)perspective.get_float("znear");

				// aspectRatio is optional per glTF 2.0 spec — renderer uses viewport aspect when absent.
				if (try yfov && try znear)
				{
					self.perspective = {
						aspectRatio ?? 0.0f,
						yfov,
						zfar ?? 0.0f,
						znear,
					};
				}
			}
		}
		if (cameraType == "orthographic")
		{
			self.type = ORTHOGRAPHIC;
			Object*? orthographic = json.get("orthographic");
			if (try orthographic)
			{
				float? xmag = (float)orthographic.get_float("xmag");
				float? ymag = (float)orthographic.get_float("ymag");
				float? zfar = (float)orthographic.get_float("zfar");
				float? znear = (float)orthographic.get_float("znear");

				if (try xmag && try ymag && try zfar && try znear)
				{
					self.orthographic = { xmag, ymag, zfar, znear };
				}
			}
		}
	}
}

fn void? Material.from_json(&self, Object* json, Gltf data)
{
	String? alphaMode = json.get_string("alphaMode");
	Object*? pbrMetallicRoughness = json.get("pbrMetallicRoughness");
	Object*? occlusionTexture = json.get("occlusionTexture");
	Object*? normalTexture = json.get("normalTexture");
	Object*? emissiveTexture = json.get("emissiveTexture");
	Object*? emissiveFactor = json.get("emissiveFactor");

	TextureInfo default_texture = {
		.source = -1,
		.sampler = -1,
		.rotation = 0,
		.offset = { 0, 0 },
		.scale = { 1.0, 1.0 }
	};

	self.doubleSided = json.get_bool("doubleSided") ?? false;
	String? name = json.get_string("name");
	if (try name) self.name = name.copy(mem);

	self.baseColorFactor = { 1.0, 1.0, 1.0, 1.0 };
	self.emissiveFactor = { 0.0, 0.0, 0.0, 1.0 };

	// glTF spec defaults for metallic/roughness are 1.0 (used when the
	// material omits the factor, which a tool does when a texture drives the
	// channel — omission means "multiply by 1", not "zero out").
	self.roughnessFactor = 1.0;
	self.metallicFactor = 1.0;
	self.emissiveStrength = 1.0;
	self.occlusionTexture = self.occlusionTexture.from_json(occlusionTexture) ?? default_texture;
	self.normalTexture = self.normalTexture.from_json(normalTexture) ?? default_texture;
	self.emissiveTexture = self.emissiveTexture.from_json(emissiveTexture) ?? default_texture;
	self.baseColorTexture = default_texture;
	self.metallicRoughnessTexture = default_texture;

	self.alphaCutOff = (float)json.get_float("alphaCutoff") ?? 0.5;
	self.alphaMode = OPAQUE;

	if (try emissiveFactor)
	{
		self.emissiveFactor = {
			(float)@num(emissiveFactor.get_at(0)),
			(float)@num(emissiveFactor.get_at(1)),
			(float)@num(emissiveFactor.get_at(2)),
			1.0
		};
	}

	// KHR_materials_emissive_strength scales emissiveFactor past the 0..1 the
	// core factor is clamped to; absent means the 1.0 set above.
	@when_extended(json, EMISSIVE_STRENGTH_EXTENSION ; Object* extension)
	{
		if (try strength = extension.get("emissiveStrength") && is_json_number(strength))
		{
			self.emissiveStrength = (float)@num(strength);
		}
	};

	// Khronos PBR material extensions — see materials_pbr_ext.c3.
	parse_material_pbr_extensions(self, json, &data);

	if (try alphaMode)
	{
		switch (alphaMode)
		{
			case "BLEND":
				self.alphaMode = BLEND;
			case "MASK":
				self.alphaMode = MASK;
			case "CUTOFF":
				self.alphaMode = CUTOFF;
		}
	}

	if (try pbrMetallicRoughness)
	{
		double? metallicFactor = pbrMetallicRoughness.get_float("metallicFactor");
		double? roughnessFactor = pbrMetallicRoughness.get_float("roughnessFactor");

		Object*? baseColorTexture = pbrMetallicRoughness.get("baseColorTexture");
		Object*? baseColorFactor = pbrMetallicRoughness.get("baseColorFactor");
		Object*? metallicRoughnessTexture = pbrMetallicRoughness.get("metallicRoughnessTexture");

		self.baseColorTexture = self.baseColorTexture.from_json(baseColorTexture) ?? default_texture;
		self.metallicRoughnessTexture = self.metallicRoughnessTexture.from_json(
			metallicRoughnessTexture
		) ?? default_texture;

		// Apply each factor independently — a material may specify one and omit
		// the other (e.g. metallicFactor:0 with roughnessFactor left at the 1.0
		// default when a roughness texture drives the channel).
		if (try metallicFactor)
		{
			self.metallicFactor = (float)metallicFactor;
		}
		if (try roughnessFactor)
		{
			self.roughnessFactor = (float)roughnessFactor;
		}

		if (try baseColorFactor)
		{
			self.baseColorFactor = {
				(float)@num(baseColorFactor.get_at(0)),
				(float)@num(baseColorFactor.get_at(1)),
				(float)@num(baseColorFactor.get_at(2)),
				(float)@num(baseColorFactor.get_at(3))
			};
		}
	}

	if (self.occlusionTexture.source > -1)
	{
		Texture texture = data.textures[self.occlusionTexture.source];
		self.occlusionTexture.source = texture.source;
		self.occlusionTexture.sampler = texture.sampler;
	}

	if (self.normalTexture.source > -1)
	{
		Texture texture = data.textures[self.normalTexture.source];
		self.normalTexture.source = texture.source;
		self.normalTexture.sampler = texture.sampler;
	}

	if (self.emissiveTexture.source > -1)
	{
		Texture texture = data.textures[self.emissiveTexture.source];
		self.emissiveTexture.source = texture.source;
		self.emissiveTexture.sampler = texture.sampler;
	}

	if (self.baseColorTexture.source > -1)
	{
		Texture texture = data.textures[self.baseColorTexture.source];
		self.baseColorTexture.source = texture.source;
		self.baseColorTexture.sampler = texture.sampler;
	}

	if (self.metallicRoughnessTexture.source > -1)
	{
		Texture texture = data.textures[self.metallicRoughnessTexture.source];
		self.metallicRoughnessTexture.source = texture.source;
		self.metallicRoughnessTexture.sampler = texture.sampler;
	}
}

fn Texture Texture.from_json(&self, Object* data)
{
	self.sampler = data.get_int("sampler") ?? -1;
	self.source = data.get_int("source") ?? -1;

	// KHR_texture_basisu points at a KTX2 image instead of the core `source`,
	// which the exporter omits entirely when the extension is required. Its
	// source wins when both are present: the KTX2 is the higher-quality copy
	// and the core one is only a fallback for loaders without the extension.
	@when_extended(data, TEXTURE_BASISU_EXTENSION ; Object* extension)
	{
		int? basisu_source = extension.get_int("source");
		if (try basisu_source) self.source = basisu_source;
	};
	// Our own name for a KTX2 of plain blocks, spelled the same way.
	@when_extended(data, TEXTURE_KTX2_EXTENSION ; Object* extension)
	{
		int? ktx2_source = extension.get_int("source");
		if (try ktx2_source) self.source = ktx2_source;
	};

	return *self;
}

fn TextureInfo TextureInfo.from_json(&self, Object* data)
{
	TextureInfo info = { .source = -1, .sampler = -1, .rotation = 0, .offset = { 0, 0 }, .scale = { 1.0, 1.0 } };

	info.source = data.get_int("index") ?? -1;

	@when_extended(data, TEXTURE_TRANSFORM_EXTENSION ; Object* extension)
	{
		Object*? offset = extension.get("offset");
		Object*? scale = extension.get("scale");

		if (try offset) info.offset = { (float)@num(offset.get_at(0)), (float)@num(offset.get_at(1)) };
		if (try scale) info.scale = { (float)@num(scale.get_at(0)), (float)@num(scale.get_at(1)) };

		info.rotation = (float)extension.get_float("rotation") ?? 0.0;
	};

	return info;
}

fn void Sampler.from_json(&self, Object* json)
{
	int? magFilter = json.get_int("magFilter");
	int? minFilter = json.get_int("minFilter");
	int? wrapS = json.get_int("wrapS");
	int? wrapT = json.get_int("wrapT");

	self.wrap_s = REPEAT;
	self.wrap_t = REPEAT;

	if (try wrapS)
	{
		switch (wrapS)
		{
			case 33071:
				self.wrap_s = CLAMP_TO_EDGE;
			case 33648:
				self.wrap_s = MIRRORED_REPEAT;
			case 10497:
				self.wrap_s = REPEAT;
		}
	}

	if (try wrapT)
	{
		switch (wrapT)
		{
			case 33071:
				self.wrap_t = CLAMP_TO_EDGE;
			case 33648:
				self.wrap_t = MIRRORED_REPEAT;
			case 10497:
				self.wrap_t = REPEAT;
		}
	}

	if (try magFilter)
	{
		switch (magFilter)
		{
			case 9728:
				self.magFilter = NEAREST;
			case 9729:
				self.magFilter = LINEAR;
		}
	}

	if (try minFilter)
	{
		switch (minFilter)
		{
			case 9728:
				self.minFilter = NEAREST;
			case 9729:
				self.minFilter = LINEAR;
			case 9984:
				self.minFilter = NEAREST_MIPMAP_NEAREST;
			case 9985:
				self.minFilter = LINEAR_MIPMAP_NEAREST;
			case 9986:
				self.minFilter = NEAREST_MIPMAP_LINEAR;
			case 9987:
				self.minFilter = LINEAR_MIPMAP_LINEAR;
		}
	}
}

fn void Animation.from_json(&self, Object* json, Allocator allocator)
{
	self.samplers.init(allocator);
	self.channels.init(allocator);

	String? name = json.get_string("name");
	Object*? channels = json.get("channels");
	Object*? samplers = json.get("samplers");

	if (try name) self.name = name.copy(mem);
	if (try samplers)
	{
		foreach (sampler : samplers.array)
		{
			AnimationSampler animation_sampler;

			int? input = sampler.get_int("input");
			int? output = sampler.get_int("output");
			String? interpolation = sampler.get_string("interpolation");

			if (try input) animation_sampler.input = (uint)input;
			if (try output) animation_sampler.output = (uint)output;
			if (try interpolation)
			{
				switch (interpolation)
				{
					case "LINEAR":
						animation_sampler.interpolation = LINEAR;
					case "STEP":
						animation_sampler.interpolation = STEP;
					case "CUBICSPLINE":
						animation_sampler.interpolation = CUBICSPLINE;
				}
			}
			self.samplers.push(animation_sampler);
		}
	}

	if (try channels)
	{
		foreach (channel : channels.array)
		{
			Channel channel_data;
			int? sampler = channel.get_int("sampler");
			Object*? target = channel.get("target");

			if (try sampler) channel_data.sampler = (uint)sampler;
			if (try target)
			{
				int? node = target.get_int("node");
				String? path = target.get_string("path");

				@when_extended(target, ANIMATION_POINTER_EXTENSION ; Object* extension)
				{
					String? pointer = extension.get_string("pointer");
					if (try pointer) channel_data.target.pointer = pointer.copy(mem);
				};

				if (try node) channel_data.target.node = (uint)node;
				if (try path)
				{
					switch (path)
					{
						case "translation":
							channel_data.target.path = TRANSLATION;
						case "rotation":
							channel_data.target.path = ROTATION;
						case "scale":
							channel_data.target.path = SCALE;
						case "weights":
							channel_data.target.path = WEIGHTS;
						case "pointer":
							channel_data.target.path = POINTER;
					}
				}
			}
			self.channels.push(channel_data);
		}
	}
}

fn void Animation.free(&self)
{
	foreach (channel : self.channels)
	{
		if (channel.target.path == POINTER) channel.target.pointer.free(mem);
	}
	self.channels.free();
	self.samplers.free();
	self.name.free(mem);
}

fn void Skin.from_json(&self, Object* json, Allocator allocator)
{
	self.joints.init(allocator);

	String? name = json.get_string("name");
	Object*? joints = json.get("joints");

	int? skeleton = json.get_int("skeleton");
	int? inverseBindMatrices = json.get_int("inverseBindMatrices");

	if (try name) self.name = name.copy(mem);
	if (try skeleton) self.skeleton = (uint)skeleton;
	if (try inverseBindMatrices) self.inverseBindAccessor = (uint)inverseBindMatrices;
	if (try joints)
	{
		foreach (joint : joints.array) self.joints.push((uint)@num(joint));
	}
}

fn void Skin.free(&self)
{
	self.joints.free();
	self.name.free(mem);
}

fn void Light.from_json(&self, Object* json)
{
	String? name = json.get_string("name");
	String? type = json.get_string("type");
	float? intensity = (float)json.get_float("intensity");
	float? range = (float)json.get_float("range");
	Object*? color = json.get("color");
	Object*? spot = json.get("spot");

	self.color = { 1, 1, 1 };

	// if (try name) self.name = name.copy(mem);
	if (try color)
	{
		self.color = { (float)@num(color.get_at(0)), (float)@num(color.get_at(1)), (float)@num(color.get_at(2)) };
	}

	if (try intensity) self.intensity = intensity;
	if (try range) self.range = range;
	if (try type)
	{
		switch (type)
		{
			case "directional":
				self.type = DIRECTIONAL;
			case "point":
				self.type = POINT;
			case "spot":
				self.type = SPOT;
		}
	}

	if (try spot && self.type == SPOT)
	{
		self.inner_cone_angle = (float)spot.get_float("innerConeAngle") ?? 0.0;
		self.outer_cone_angle = (float)spot.get_float("outerConeAngle") ?? math::PI / 4.0;
	}
}

fn void AreaLight.from_json(&self, Object* json, Allocator allocator)
{
	String? name = json.get_string("name");
	String? shape = json.get_string("shape");
	Object*? color = json.get("color");
	self.color = { 1, 1, 1 };
	self.width = (float)json.get_float("width") ?? 1.0f;
	self.height = (float)json.get_float("height") ?? self.width;
	self.power_watts = (float)json.get_float("powerWatts") ?? 10.0f;
	self.spread = (float)json.get_float("spread") ?? (float)math::PI;
	self.range = (float)json.get_float("range") ?? 0.0f;
	// `mem`, not `allocator`: Gltf.free releases the name with `mem`, and a
	// document parsed into tmem (an inventory pass) would otherwise hand that
	// free a pointer the heap never issued. CollisionFilter.from_json does the same.
	if (try name) self.name = name.copy(mem);
	if (try color) self.color = { (float)@num(color.get_at(0)), (float)@num(color.get_at(1)), (float)@num(color.get_at(2)) };
	if (try shape)
	{
		switch (shape)
		{
			case "square": self.shape = SQUARE;
			case "disk": self.shape = DISK;
			case "ellipse": self.shape = ELLIPSE;
			default: self.shape = RECTANGLE;
		}
	}
}

fn ParseResult? parse_metadata(InStream stream, Allocator allocator = mem) @private
{
	ParseResult result;
	Gltf* content = &result.gltf;
	// Explicitly init all Lists/HashMaps so they use the passed allocator
	// instead of defaulting to tmem (which crashes on wasm32 second call).
	content.nodes.init(allocator);
	content.scenes.init(allocator);
	content.meshes.init(allocator);
	content.buffers.init(allocator);
	content.bufferViews.init(allocator);
	content.images.init(allocator);
	content.accessors.init(allocator);
	content.cameras.init(allocator);
	content.samplers.init(allocator);
	content.textures.init(allocator);
	content.animations.init(allocator);
	content.area_lights.init(allocator);
	content.lights.init(allocator);
	content.extensions.init(allocator);
	content.extras.init(allocator);
	content.materials.init(allocator);
	content.skins.init(allocator);
	content.shapes.init(allocator);
	content.physics_joints.init(allocator);
	content.physics_materials.init(allocator);
	content.collision_filters.init(allocator);
	content.colliders.init(allocator);
	content.motions.init(allocator);
	content.navigation_profiles.init(allocator);
	content.files.init(allocator);

	defer catch content.free();

	// The JSON tree below is scratch. Every value in it is copied into `content`
	// before this returns, and the tree is thrown away at the end — which is why
	// it can come out of the temp pool rather than the heap. Declared before the
	// tree's own `defer free`, so this pop runs after it.
	//
	// It is the difference between a handful of allocations and tens of
	// thousands: a glTF's metadata is one Object per JSON value, and the pool
	// hands those out by bumping a pointer.
	PoolState json_pool = mem::temp_push();
	defer mem::temp_pop(json_pool);

	Object*? gltfJson;
	char[12] gltf_header;

	if (catch err = stream.read(&gltf_header))
	{
		io::printfn("GLTF parsing error %s", err);
		return JSON_PARSE_FAILED~;
	}

	// if magic bytes == glTF, it means its in glb format
	bool is_glb = (gltf_header[0..3] == "glTF");

	if (is_glb)
	{
		char[8] json_header;
		char[8] binary_header;

		uint version = bitcast(*(char[4]*)gltf_header[4..7], uint);
		uint gltf_size = bitcast(*(char[4]*)gltf_header[8..11], uint);

		if (version != 2)
		{
			return UNSUPPORTED_GLTF_VERSION~;
		}

		if (catch err = stream.read(&json_header))
		{
			return JSON_PARSE_FAILED~;
		}

		uint json_chunk_length = bitcast(*(char[4]*)json_header[0..3], uint);
		char[4] json_chunk_type = json_header[4..7];

		if (catch err = stream.read(&json_header))
		{
			return JSON_PARSE_FAILED~;
		}

		if (json_chunk_type[0..] != "JSON")
		{
			return UNSUPPORTED_GLTF_VERSION~;
		}

		stream.seek(20, SeekOrigin.FROM_START)!;
		char[] json_buf = alloc::new_array(tmem, char, json_chunk_length);
		stream.read(json_buf)!;
		gltfJson = json::parse(tmem, (String)json_buf);
		stream.seek((sz)20 + json_chunk_length, SeekOrigin.FROM_START)!;

		// Record GLB binary chunk layout for deferred loading.
		//
		// The BIN chunk is optional — a .glb holding only JSON is a valid
		// document, which is what a file carrying metadata and a scene graph
		// with no geometry looks like. Whether one follows is decided from the
		// total size in the header rather than by attempting the read: reading
		// past the end does not fail here, it leaves binary_header holding
		// whatever was already on the stack, which then fails the "BIN\0" test
		// and refuses a file that is perfectly well formed.
		result.is_glb = true;
		result.glb_binary_offset = 0;
		result.glb_binary_length = 0;

		if ((sz)gltf_size >= (sz)20 + (sz)json_chunk_length + 8)
		{
			if (catch err = stream.read(&binary_header))
			{
				return JSON_PARSE_FAILED~;
			}

			uint binary_chunk_length = bitcast(*(char[4]*)binary_header[0..3], uint);
			char[4] binary_chunk_type = binary_header[4..7];

			if (binary_chunk_type[0..] != "BIN\0")
			{
				return UNSUPPORTED_GLTF_VERSION~;
			}

			result.glb_binary_offset = (sz)gltf_size - binary_chunk_length;
			result.glb_binary_length = binary_chunk_length;
		}
	}
	else
	{
		sz total_size = (sz)stream.size()!;
		stream.seek(0, SeekOrigin.FROM_START)!;
		char[] json_buf = alloc::new_array(tmem, char, total_size);
		stream.read(json_buf)!;
		gltfJson = json::parse(tmem, (String)json_buf);
	}

	if (catch err = gltfJson)
	{
		io::printfn("%s", err);
		return JSON_PARSE_FAILED~;
	}

	defer gltfJson.free();

	// JSON data
	Object*? scenes = gltfJson.get("scenes");
	Object*? nodes = gltfJson.get("nodes");
	Object*? meshes = gltfJson.get("meshes");
	Object*? bufferViews = gltfJson.get("bufferViews");
	Object*? accessors = gltfJson.get("accessors");
	Object*? buffers = gltfJson.get("buffers");
	Object*? cameras = gltfJson.get("cameras");
	Object*? materials = gltfJson.get("materials");
	Object*? images = gltfJson.get("images");
	Object*? samplers = gltfJson.get("samplers");
	Object*? textures = gltfJson.get("textures");
	Object*? animations = gltfJson.get("animations");
	Object*? skins = gltfJson.get("skins");
	Object*? files = gltfJson.get("files");

	content.extras_json = read_extras(&content.extras, gltfJson);

	// For GLB, buffer.source_offset is 0 (data starts at beginning of binary chunk)
	// The absolute file offset is stored in result.glb_binary_offset

	@when_extended(gltfJson, IMPLICIT_SHAPES_EXTENSION ; Object* extension)
	{
		Object*? shapes = extension.get("shapes");
		if (try shapes)
		{
			foreach (shape : shapes.array) content.shapes.push((Shape) { }.from_json(shape));
		}
	};

	@when_extended(gltfJson, RIGID_BODIES_EXTENSION ; Object* extension)
	{
		Object*? physics_materials = extension.get("physicsMaterials");
		Object*? physics_joints = extension.get("physicsJoints");
		Object*? collision_filters = extension.get("collisionFilters");

		if (try physics_joints)
		{
			foreach (joint : physics_joints.array)
			{
				content.physics_joints.push((PhysicsJoint) { }.from_json(joint, allocator));
			}
		}

		if (try physics_materials)
		{
			foreach (material : physics_materials.array)
			{
				content.physics_materials.push((PhysicsMaterial) { }.from_json(material));
			}
		}

		if (try collision_filters)
		{
			foreach (filter : collision_filters.array)
			{
				content.collision_filters.push((CollisionFilter) { }.from_json(filter, allocator));
			}
		}
	};

	@when_extended(gltfJson, PHYSICS_NAVIGATION_EXTENSION ; Object* extension)
	{
		Object*? profiles = extension.get("profiles");
		if (try profiles && (extension.get_int("version") ?? 0) == 1)
		{
			foreach (profile : profiles.array)
			{
				// Object.get reads the union as a map, so a non-object entry
				// must never reach from_json.
				if (!profile.is_map()) continue;
				content.navigation_profiles.push((NavigationProfile) { }.from_json(profile, allocator));
			}
		}
	};

	@when_extended(gltfJson, PUNCTUAL_LIGHT_EXTENSION ; Object* extension)
	{
		Object*? lights = extension.get("lights");

		// Parse light extension
		if (try lights)
		{
			foreach (light : lights.array)
			{
				Light data;
				data.from_json(light);

				if (data.range == 0 && data.type == POINT)
				{
					data.range = 50.0;
				}

				content.lights.push(data);
			}
		}
	};
	@when_extended(gltfJson, AREA_LIGHT_EXTENSION ; Object* extension)
	{
		Object*? lights = extension.get("lights");
		if (try lights)
		{
			foreach (light : lights.array)
			{
				AreaLight data;
				data.from_json(light, allocator);
				content.area_lights.push(data);
			}
		}
	};

	// Parse glTF 2.1 external files
	if (try files)
	{
		foreach (file_obj : files.array)
		{
			if (!file_obj.is_map()) continue;
			ExternalFile data;
			data.from_json(file_obj);
			content.files.push(data);
		}
	}

	// Parse scenes
	if (try scenes)
	{
		foreach (scene : scenes.array)
		{
			Scene data;
			data.from_json(scene, allocator);
			content.scenes.push(data);
		}
	}

	// Parse meshes
	if (try meshes)
	{
		foreach (mesh : meshes.array)
		{
			Mesh data;
			data.from_json(mesh, allocator);
			content.meshes.push(data);
		}
	}

	// // Parse nodes
	if (try nodes)
	{
		foreach (uint i, node : nodes.array)
		{
			Node data;
			data.from_json(node, content, allocator);
			content.nodes.push(data);

			if (data.name == "physicsMeshDataNode")
			{
				content.meshes[data.mesh].convex_hull = true;
			}

			if (data.has_light())
			{
				Light* light = &content.lights[data.light];
				light.position = { ... data.translation };
			}
		}
	}

	if (try bufferViews)
	{
		foreach (bufferView : bufferViews.array)
		{
			BufferView data;
			data.from_json(bufferView);
			content.bufferViews.push(data);
		}
	}

	// // Parse accessors
	if (try accessors)
	{
		foreach (accessor : accessors.array)
		{
			Accessor data;
			data.from_json(accessor);
			content.accessors.push(data);
		}
	}

	// // Parse cameras
	if (try cameras)
	{
		foreach (camera : cameras.array)
		{
			Camera data;
			data.from_json(camera);
			content.cameras.push(data);
		}
	}

	if (try samplers)
	{
		foreach (sampler : samplers.array)
		{
			Sampler data;
			data.from_json(sampler);
			content.samplers.push(data);
		}
	}

	if (try textures)
	{
		foreach (texture : textures.array)
		{
			Texture data;
			data.from_json(texture);
			content.textures.push(data);
		}
	}

	// // Parse materials
	if (try materials)
	{
		foreach (json : materials.array)
		{
			Material material;
			material.from_json(json, *content)!;
			// CUSTOM_materials_layers extension — see materials_layers.c3.
			material.layers_ext.from_json(json, content, allocator);
			content.materials.push(material);
		}
	}
	// // Parse buffers
	if (try buffers)
	{
		foreach (buffer : buffers.array)
		{
			Buffer data;
			data.from_json(buffer)!;

			if (is_glb)
			{
				data.source_offset = 0;
			}

			content.buffers.push(data);
		}
	}

	// // Parse images
	if (try images)
	{
		foreach (image : images.array)
		{
			Image data;
			data.from_json(image)!;
			content.images.push(data);
		}
	}

	// Parse animations
	if (try animations)
	{
		foreach (animation : animations.array)
		{
			Animation data;
			data.from_json(animation, allocator);

			foreach (channel_index, channel : data.channels)
			{
				AnimationSampler sampler = data.samplers[channel.sampler];
				Accessor time_accessor = content.accessors[sampler.input];
				Accessor value_accessor = content.accessors[sampler.output];

				if (time_accessor.max[0] != 0)
				{
					data.max_time = time_accessor.max[0];
				}

				if (time_accessor.min[0] != 0)
				{
					data.min_time = time_accessor.min[0];
				}
			}

			content.animations.push(data);
		}
	}

	// Parse skins
	if (try skins)
	{
		foreach (skin : skins.array)
		{
			Skin data;
			data.from_json(skin, allocator);
			content.skins.push(data);
		}
	}

	foreach (uint i, node : content.nodes)
	{
		Node* parent_node = content.nodes.get_ref(i);

		if (node.children.len() > 0)
		{
			foreach (child : node.children)
			{
				Node* child_node = content.nodes.get_ref(child);
				child_node.parent = parent_node;
			}
		}
	}

	return result;
}

fn void Gltf.free(Gltf* self)
{
	foreach (mesh : self.meshes) mesh.free();
	foreach (node : self.nodes) node.free();
	foreach (buffer : self.buffers) buffer.free();
	foreach (scene : self.scenes) scene.free();
	foreach (animation : self.animations) animation.free();
	foreach (joint : self.physics_joints) joint.free();
	foreach (&profile : self.navigation_profiles) profile.free();

	// A filter's system names were copied out of the JSON on the way in — see
	// CollisionFilter.from_json — so the document owns them, not the filter.
	foreach (filter : self.collision_filters)
	{
		foreach (system : filter.systems) system.free(mem);
		foreach (system : filter.colliding_with) system.free(mem);
		foreach (system : filter.not_colliding) system.free(mem);
		filter.free();
	}
	foreach (image : self.images) image.free();
	foreach (skin : self.skins) skin.free();

	// CUSTOM_materials_layers extension — see materials_layers.c3.
	foreach (material : self.materials)
	{
		material.name.free(mem);
		material.layers_ext.free();
	}

	foreach (collider : self.colliders) collider.free();
	foreach (&ef : self.files) ef.free();
	self.files.free();
	self.colliders.free();
	self.motions.free();
	self.navigation_profiles.free();
	self.collision_filters.free();
	self.physics_materials.free();
	self.physics_joints.free();

	self.shapes.free();
	self.cameras.free();
	self.accessors.free();
	self.bufferViews.free();
	self.buffers.free();
	self.scenes.free();
	self.nodes.free();

	self.images.free();
	self.meshes.free();
	self.materials.free();
	self.textures.free();
	self.samplers.free();
	self.lights.free();
	foreach (&light : self.area_lights) light.name.free(mem);
	self.area_lights.free();
	self.extensions.free();
	self.animations.free();
	self.skins.free();
	self.extras.release();
	if (self.extras_json.len > 0) self.extras_json.free(mem);
}

fn Node? Gltf.find_node(Gltf* self, String name)
{
	foreach (data : self.nodes)
	{
		if (data.name == name)
		{
			return data;
		}
	}
	return KEY_NOT_FOUND~;
}


fn Mesh? Gltf.find_mesh(Gltf* self, String name)
{
	foreach (data : self.meshes)
	{
		if (data.name == name)
		{
			return data;
		}
	}
	return KEY_NOT_FOUND~;
}

macro bool Node.equals(self, Node b) @operator(==) => self.name == b.name;

fn uint Accessor.componentLen(Accessor* self)
{
	switch (self.type)
	{
		case AccessorType.SCALAR:
			return 1;
		case AccessorType.VEC2:
			return 2;
		case AccessorType.VEC3:
			return 3;
		case AccessorType.VEC4:
			return 4;
		case AccessorType.MAT2:
			return 4;
		case AccessorType.MAT3:
			return 9;
		case AccessorType.MAT4:
			return 16;
	}
}

fn uint Accessor.stride(Accessor self)
{
	return self.dataSize() * self.componentLen();
}

fn uint Accessor.dataSize(Accessor self)
{
	switch (self.data_type)
	{
		case DataType.ICHAR:
			return ichar::size;
		case DataType.CHAR:
			return char::size;
		case DataType.SHORT:
			return short::size;
		case DataType.USHORT:
			return ushort::size;
		case DataType.UINT:
			return uint::size;
		case DataType.FLOAT:
			return float::size;
	}
}

// Returns matrix from node transform, scale, rotation
// A node states its transform either as a matrix or as a translation/rotation/
// scale triple, never as both — so reading the triple alone drops the transform
// of every node that chose the matrix, and `global_matrix` then hands back a
// chain with those links missing. That is how a COLLADA export loses the `Z_UP`
// node it puts above everything else and arrives lying on its back.
//
// `matrix` starts out the identity and `from_json` writes it only when the file
// states one, so "not the identity" is the same question as "was one stated" —
// and where a file did state the identity, the two answers agree.
fn Matrix4f Node.local_matrix(&self)
{
	Matrix4f identity = matrix::IDENTITY4;
	for (usz i = 0; i < 16; i++)
	{
		// Exact, because this asks what the parser wrote and not whether some
		// computed matrix came out near enough to the identity.
		if (self.matrix.m[i] != identity.m[i]) return self.matrix;
	}
	return to_matrix(self.translation, self.scale, self.rotation);
}

// Spherical linear interpolation between two unit quaternions. Local copy so
// this lib doesn't depend on the C3 stdlib's Quaternionf.slerp, which has a
// `cos(dot)` where it should be `acos(dot)` (computes the wrong angle and
// produces a non-uniform angular-velocity profile within each segment).
fn Quaternionf slerp(Quaternionf a, Quaternionf b, float t)
{
	float[<4>] q1 = a.v;
	float[<4>] q2 = b.v;

	float cos_half_theta = q1[0]*q2[0] + q1[1]*q2[1] + q1[2]*q2[2] + q1[3]*q2[3];

	// Pick the shorter great-circle arc.
	if (cos_half_theta < 0)
	{
		q2 = -q2;
		cos_half_theta = -cos_half_theta;
	}

	// Quaternions essentially equal — return a (avoids div by ~0).
	if (cos_half_theta >= 0.9995f)
	{
		float[<4>] r = q1 + (q2 - q1) * t;
		return (Quaternionf) { .v = r.normalize() };
	}

	float half_theta = math::acos(cos_half_theta);
	float sin_half_theta = math::sqrt(1.0f - cos_half_theta * cos_half_theta);
	float ratio_a = math::sin((1.0f - t) * half_theta) / sin_half_theta;
	float ratio_b = math::sin(t * half_theta) / sin_half_theta;
	return (Quaternionf) { .v = q1 * ratio_a + q2 * ratio_b };
}

fn Matrix4f to_matrix(Vec3 translation, Vec3 scale, Quaternionf rotation)
{
	Matrix4f translation_matrix = {
		1, 0, 0, 0,                                        // column 0
		0, 1, 0, 0,                                        // column 1
		0, 0, 1, 0,                                        // column 2
		translation.x, translation.y, translation.z, 1.0,  // column 3
		};

	Matrix4f scale_matrix = { scale.x, 0, 0, 0, 0, scale.y, 0, 0, 0, 0, scale.z, 0, 0.0, 0.0, 0.0, 1.0, };

	return translation_matrix * rotation.to_matrix() * scale_matrix;
}

fn Matrix4f Node.global_matrix(self)
{
	Matrix4f global_matrix = self.local_matrix();
	Node* node = &self;

	while (node.parent != null)
	{
		global_matrix = node.parent.local_matrix().mul(global_matrix);
		node = node.parent;
	}

	return global_matrix;
}

fn char[]? parse_base64(char[] data, sz size) @private
{
	sz offset = ((String)data).index_of_char(';')! + 8;
	char[]? buffer_data = base64::decode(mem, data[offset..]);

	if (catch err = buffer_data)
	{
		io::printfn("Buffer parsing error: '%s'.", err);
		return BROKEN_BUFFER~;
	}
	return buffer_data;
}
macro @when_extended(Object* object, String extension_name; @callback(Object* extension))
{
	Object*? extension = object.get("extensions");
	// Check if object has gltf extension, and then return it.
	if (try extension && try extension.get(extension_name))
	{
		@callback(extension.get(extension_name)!!);
	}
}
