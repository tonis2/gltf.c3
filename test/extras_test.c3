// glTF `extras`: the root object's, and a node's.
module gltf_extras_test @test;

import std::io;
import std::io::file;
import std::core;
import std::collections::object;
import std::encoding::json;
import gltf;
import gltf_extras_test::same;

// A file with extras in both places, and one non-string value in each that the
// string map drops and `extras_json` keeps.
const String WITH_EXTRAS = `
{
  "asset": { "version": "2.0" },
  "extras": { "plan": "biped", "tags": "biped, swimming", "count": 3 },
  "scene": 0,
  "scenes": [ { "nodes": [0] } ],
  "nodes": [ { "name": "root", "extras": { "note": "on the node", "n": 1 } } ]
}
`;

// The same file with nothing declared. Opening it has to work, and the map has
// to come back empty rather than absent — every reader indexes it either way.
const String NO_EXTRAS = `
{
  "asset": { "version": "2.0" },
  "scene": 0,
  "scenes": [ { "nodes": [0] } ],
  "nodes": [ { "name": "root" } ]
}
`;

// A macro, not a function: every fn in an @test module is collected as a test.
macro void @write_fixture(String path, String json)
{
	file::save(path, (char[])json)!!;
}

fn void test_root_extras_round_trip()
{
	String path = "test/out_extras.gltf";
	@write_fixture(path, WITH_EXTRAS);
	defer (void)file::delete(path);

	GltfStream stream = gltf::open(path)!!;
	defer stream.close();

	// The root's own extras — what a pack's metadata rides on.
	assert(stream.gltf.extras.get("plan")!! == "biped");
	assert(stream.gltf.extras.get("tags")!! == "biped, swimming");

	// Anything that is not a string is dropped from the map, so a reader never
	// has to ask what a number would have been spelled as. The text keeps it.
	assert(@ok(stream.gltf.extras.get("count")) == false);
	assert(stream.gltf.extras.len() == 2);
	assert(stream.gltf.extras_json.contains(`"count":3`));

	// A node's extras still work, and are a separate map from the root's.
	assert(stream.gltf.nodes[0].extras.get("note")!! == "on the node");
	assert(stream.gltf.nodes[0].extras.len() == 1);
	assert(@ok(stream.gltf.extras.get("note")) == false);
}

<*
 The keys and values outlive the JSON they were parsed from.

 They are read out of a tree that `parse_gltf` frees before it returns, so a map
 holding the original slices would compare and print released memory — which
 reads correctly often enough to pass a test written without this in mind. The
 second read is what makes the check mean something: it forces the allocator to
 hand back the parse tree's pages before the first file's strings are touched.
*>
fn void test_extras_survive_the_parse_tree()
{
	String first = "test/out_extras_a.gltf";
	String second = "test/out_extras_b.gltf";
	@write_fixture(first, WITH_EXTRAS);
	@write_fixture(second, WITH_EXTRAS);
	defer (void)file::delete(first);
	defer (void)file::delete(second);

	GltfStream a = gltf::open(first)!!;
	defer a.close();

	GltfStream b = gltf::open(second)!!;
	b.close();

	assert(a.gltf.extras.get("plan")!! == "biped");
	assert(a.gltf.nodes[0].extras.get("note")!! == "on the node");
}

fn void test_a_file_without_extras_still_opens()
{
	String path = "test/out_no_extras.gltf";
	@write_fixture(path, NO_EXTRAS);
	defer (void)file::delete(path);

	GltfStream stream = gltf::open(path)!!;
	defer stream.close();

	assert(stream.gltf.extras.len() == 0);
	assert(stream.gltf.nodes[0].extras.len() == 0);
	assert(stream.gltf.nodes[0].name == "root");
	assert(stream.gltf.extras_json == "");
	assert(stream.gltf.nodes[0].extras_json == "");
}

// Every JSON type, on a node and on the file, as a Blender export would carry a
// level's tags and markers. `whole` is a float with nothing after the point.
const String EVERY_TYPE = `
{
  "asset": { "version": "2.0" },
  "extras": { "region": "lumbridge", "version": 3, "scale": 0.25, "tagged": true, "grid": [16, 16] },
  "scene": 0,
  "scenes": [ { "nodes": [0] } ],
  "nodes": [ { "name": "marker", "extras": {
    "piece": "wall_stone", "walk": true, "water": false, "nothing": null,
    "count": 42, "negative": -7, "big": 9007199254740993,
    "ratio": 0.1, "third": 0.3333333333333333, "tiny": 1.5e-8, "whole": 2.0,
    "footprint": [2, 1],
    "mixed": [1, "two", true, null, [3], { "k": "v" }],
    "interior": { "floor": 1, "lit": true, "name": "cellar \"under\" \\ the inn\n" },
    "empty_list": [], "empty_object": {},
    "unicode": "Lumbridge – café"
  } } ]
}
`;

fn void test_extras_json_keeps_every_type()
{
	String path = "test/out_extras_types.gltf";
	@write_fixture(path, EVERY_TYPE);
	defer (void)file::delete(path);

	GltfStream stream = gltf::open(path)!!;
	defer stream.close();

	@pool()
	{
		Object* node = json::parse(tmem, stream.gltf.nodes[0].extras_json)!!;
		assert(node.get_string("piece")!! == "wall_stone");
		assert(node.get("walk")!!.is_bool() && node.get("walk")!!.b);
		assert(node.get("water")!!.is_bool() && !node.get("water")!!.b);
		assert(node.get("nothing")!!.is_null());
		assert(node.get_int("count")!! == 42);
		assert(node.get_int("negative")!! == -7);
		assert(node.get_long("big")!! == 9007199254740993);
		assert(node.get("ratio")!!.is_float() && node.get("ratio")!!.f == 0.1);
		assert(node.get("third")!!.f == 0.3333333333333333);
		assert(node.get("tiny")!!.f == 1.5e-8);
		assert(node.get("whole")!!.is_float() && node.get("whole")!!.f == 2.0, "a float stays a float");

		Object* footprint = node.get("footprint")!!;
		assert(footprint.is_array() && footprint.len() == 2);
		assert(footprint.get_int_at(0)!! == 2 && footprint.get_int_at(1)!! == 1);

		Object* mixed = node.get("mixed")!!;
		assert(mixed.len() == 6);
		assert(mixed.get_int_at(0)!! == 1);
		assert(mixed.get_at(1).s == "two");
		assert(mixed.get_at(2).is_bool() && mixed.get_at(3).is_null());
		assert(mixed.get_at(4).is_array() && mixed.get_at(4).get_int_at(0)!! == 3);
		assert(mixed.get_at(5).get_string("k")!! == "v");

		Object* interior = node.get("interior")!!;
		assert(interior.get_int("floor")!! == 1);
		assert(interior.get("lit")!!.b);
		assert(interior.get_string("name")!! == "cellar \"under\" \\ the inn\n", "escapes survive the trip");

		assert(node.get("empty_list")!!.is_array() && node.get("empty_list")!!.len() == 0);
		assert(node.get("empty_object")!!.is_map() && node.get("empty_object")!!.len() == 0);
		assert(node.get_string("unicode")!! == "Lumbridge – café");
		assert(node.len() == 17, "nothing dropped and nothing added");

		// The shortest spelling that reads back exactly, not seventeen digits.
		String text = stream.gltf.nodes[0].extras_json;
		assert(text.contains(`"ratio":0.1,`) || text.contains(`"ratio":0.1}`), "0.1 is written as 0.1: %s", text);

		Object* file = json::parse(tmem, stream.gltf.extras_json)!!;
		assert(file.get_string("region")!! == "lumbridge");
		assert(file.get_int("version")!! == 3);
		assert(file.get("scale")!!.f == 0.25);
		assert(file.get("tagged")!!.b);
		assert(file.get("grid")!!.len() == 2);

		// The string map is what it always was.
		assert(stream.gltf.nodes[0].extras.len() == 2);
		assert(stream.gltf.nodes[0].extras.get("unicode")!! == "Lumbridge – café");
		assert(stream.gltf.extras.len() == 1);
	};
}

<*
 What the parser read, written back through the builder and read again, is the
 same JSON: every key, every value, every type. Compared as values rather than
 as text, because a map's key order is its own.
*>
fn void test_extras_json_round_trips_through_the_writer()
{
	String source = "test/out_extras_source.gltf";
	String trip = "test/out_extras_trip.glb";
	@write_fixture(source, EVERY_TYPE);
	defer (void)file::delete(source);
	defer (void)file::delete(trip);

	GltfStream first = gltf::open(source)!!;
	defer first.close();

	GltfBuilder builder = gltf::builder();
	defer builder.free();
	uint node = builder.add_node("marker");
	builder.add_root(node);
	builder.set_node_extras(node, first.gltf.nodes[0].extras_json);
	builder.set_extra("region", "lumbridge");
	builder.set_extra_json("version", "3");
	builder.set_extra_json("scale", "0.25");
	builder.set_extra_json("tagged", "true");
	builder.set_extra_json("grid", "[16,16]");
	builder.save_glb(trip)!!;

	GltfStream second = gltf::open(trip)!!;
	defer second.close();

	@pool()
	{
		Object* before = json::parse(tmem, first.gltf.nodes[0].extras_json)!!;
		Object* after = json::parse(tmem, second.gltf.nodes[0].extras_json)!!;
		assert(same::json(before, after), "the node's extras came back as they went");

		Object* file_before = json::parse(tmem, first.gltf.extras_json)!!;
		Object* file_after = json::parse(tmem, second.gltf.extras_json)!!;
		assert(same::json(file_before, file_after), "the file's extras came back as they went");
		assert(second.gltf.extras.get("region")!! == "lumbridge", "a string extra still reaches the map");
	};
}

// Value equality of two parsed JSON trees, types included. Its own module,
// because every fn in an @test module is a test.
module gltf_extras_test::same;
import std::collections::object;

fn bool json(Object* a, Object* b)
{
	switch
	{
		case a.is_null(): return b.is_null();
		case a.is_bool(): return b.is_bool() && a.b == b.b;
		case a.is_string(): return b.is_string() && a.s == b.s;
		case a.is_int(): return b.is_int() && a.i == b.i;
		case a.is_float(): return b.is_float() && a.f == b.f;
		case a.is_array():
			if (!b.is_array() || a.len() != b.len()) return false;
			foreach (i, item : a.array) if (!json(item, b.get_at(i))) return false;
			return true;
		case a.is_map():
			if (!b.is_map() || a.len() != b.len()) return false;
			a.@each_entry(; String key, Object* item)
			{
				Object*? other = b.get(key);
				if (catch other) return false;
				if (!json(item, other)) return false;
			};
			return true;
		default:
			return false;
	}
}
