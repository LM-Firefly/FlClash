//! The Dart side of the host's interface, written from the types of the Rust side.

use std::collections::BTreeMap;

use schemars::generate::SchemaSettings;
use serde_json::{json, Map, Value as Json};

use crate::api::{CommandSpec, StreamSpec, TopicSpec};

/// As the `format` of an integer that counts milliseconds since 1970.
const TIME: &str = "unix-ms";

/// The Core's error, which the app has a type of its own for.
const ERROR: &str = "ErrorObject";

const HEADER: &str = "\
// Generated from the types of `services/host` by its test `the_app_knows_the_interface`, which
// writes this again with `UPDATE_STATE_SAMPLES=1`. Do not edit.
// dart format off

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/host_client.dart';

const _deep = DeepCollectionEquality();

Object? _given(JsonMap json, String key) =>
    json.containsKey(key) ? json[key] : throw FormatException('no $key');
";

/// What Dart does not let a field or a value be called.
const RESERVED: [&str; 10] = [
    "case", "class", "const", "continue", "default", "enum", "in", "is", "new", "switch",
];

#[derive(Clone, Debug, PartialEq)]
enum Type {
    Void,
    /// JSON has it as Dart does, under this name.
    Plain(&'static str),
    Double,
    Time,
    Error,
    Any,
    Named(String),
    List(Box<Type>),
    Map(Box<Type>),
    Nullable(Box<Type>),
}

#[derive(Clone, Debug, PartialEq)]
struct Field {
    key: String,
    /// Nullable also where it may be left out.
    ty: Type,
    /// Whether it is always there, though it may be null.
    is_given: bool,
    /// Not under its key: it is read of all of the object.
    is_whole: bool,
    doc: String,
}

#[derive(Clone, Debug, PartialEq)]
enum Def {
    Class(Vec<Field>),
    Enum(Vec<String>),
    /// `{"tag": "name", ...fields}` with a tag, else `{"name": fields}`.
    Union(Option<String>, Vec<(String, Vec<Field>)>),
}

/// The definitions of the types that go one way.
struct Schemas(Map<String, Json>);

#[derive(Default)]
struct Written {
    def: Option<(Def, String)>,
    /// What is shown before the host said anything.
    initial: Option<String>,
    is_read: bool,
    is_sent: bool,
}

#[derive(Default)]
struct Types(BTreeMap<String, Written>);

pub(crate) fn dart(
    commands: &[CommandSpec],
    topics: &[TopicSpec],
    streams: &[StreamSpec],
) -> String {
    let settings = SchemaSettings::draft2020_12();
    let mut asked = settings.clone().for_deserialize().into_generator();
    let mut told = settings.for_serialize().into_generator();
    let commands: Vec<_> = commands
        .iter()
        .map(|command| {
            let params = (command.params)(&mut asked).to_value();
            (command.name, params, (command.answer)(&mut told).to_value())
        })
        .collect();
    let values: Vec<_> = topics
        .iter()
        .map(|topic| (topic.value)(&mut told).to_value())
        .collect();
    let watched: Vec<_> = streams
        .iter()
        .map(|stream| {
            let snapshot = (stream.snapshot)(&mut told).to_value();
            (snapshot, (stream.event)(&mut told).to_value())
        })
        .collect();
    let asked = Schemas::of(asked.take_definitions(false));
    let told = Schemas::of(told.take_definitions(false));

    let mut types = Types::default();
    let mut out = HEADER.to_owned();
    for (topic, value) in topics.iter().zip(&values) {
        let ty = told.type_of(value);
        types.take(&ty, &told, |written| &mut written.is_read);
        if let (Type::Named(name), Some(initial)) = (&ty, &topic.initial) {
            types.0.get_mut(name).unwrap().initial = Some(initial.to_string());
        }
        let (name, wire) = (camel(topic.name), quoted(topic.name));
        let (value, read) = (ty.dart(), ty.reader());
        out += &format!("\nfinal {name}Topic = HostTopic<{value}>({wire}, {read});\n");
    }
    for (stream, (snapshot, event)) in streams.iter().zip(&watched) {
        let [snapshot, event] = [snapshot, event].map(|schema| told.type_of(schema));
        for ty in [&snapshot, &event] {
            types.take(ty, &told, |written| &mut written.is_read);
        }
        out += &format!(
            "\nfinal HostStream<{}, {}> {} =\n    (method: {}, snapshot: {}, event: {});\n",
            snapshot.dart(),
            event.dart(),
            camel(stream.name),
            quoted(stream.name),
            snapshot.reader(),
            event.reader()
        );
    }
    out += "\nabstract final class HostApi {";
    for (name, params, answer) in &commands {
        let answer = told.type_of(answer);
        types.take(&answer, &told, |written| &mut written.is_read);
        out += &types.command(name, &asked.type_of(params), &answer, &asked);
    }
    out += "}\n";
    out + &joined(types.0.iter().map(|(name, written)| written.dart(name)), "")
}

impl Schemas {
    /// A union among fields becomes a type of its own, called after its tag, or
    /// `what` without one.
    fn of(mut all: Map<String, Json>) -> Self {
        let mut unions = vec![];
        for (name, schema) in &mut all {
            if !schema["oneOf"].is_null() && !schema["properties"].is_null() {
                let tag = tag_of(&schema["oneOf"][0]).unwrap_or_else(|| "what".into());
                let union = name.to_owned() + &pascal(&tag);
                let whole = json!({"$ref": format!("#/$defs/{union}"), "is_whole": true});
                unions.push((union, json!({"oneOf": schema["oneOf"].take()})));
                let field = std::mem::replace(&mut schema["properties"][&tag], whole);
                assert!(field.is_null(), "{name} has two called {tag}");
            }
        }
        for (name, union) in unions {
            let taken = all.insert(name.clone(), union);
            assert!(taken.is_none(), "two types are called {name}: rename one");
        }
        Schemas(all)
    }

    fn type_of(&self, schema: &Json) -> Type {
        if is_any(schema) {
            return Type::Any;
        }
        if let Some(target) = schema["$ref"].as_str() {
            let name = target.trim_start_matches("#/$defs/");
            return match self.0.get(name) {
                _ if name == ERROR => Type::Error,
                Some(named) if is_any(named) => Type::Plain("Object"),
                _ => Type::Named(name.into()),
            };
        }
        if let Some([one, null]) = schema["anyOf"].as_array().map(Vec::as_slice) {
            assert_eq!(null["type"], "null", "{schema}");
            return match self.type_of(one) {
                Type::Plain("Object") => Type::Any,
                one => Type::Nullable(one.into()),
            };
        }
        if let Some([kind, null]) = schema["type"].as_array().map(Vec::as_slice) {
            assert_eq!(null, "null", "{schema}");
            let mut one = schema.clone();
            one["type"] = kind.clone();
            return Type::Nullable(self.type_of(&one).into());
        }
        match schema["type"].as_str() {
            Some("null") => Type::Void,
            Some("boolean") => Type::Plain("bool"),
            Some("integer") if schema["format"] == TIME => Type::Time,
            Some("integer") => Type::Plain("int"),
            Some("number") => Type::Double,
            Some("string") if schema["enum"].is_null() => Type::Plain("String"),
            // A tuple, of which each may be of another type.
            Some("array") if schema["items"].is_null() => Type::List(Type::Any.into()),
            Some("array") => Type::List(self.type_of(&schema["items"]).into()),
            Some("object") if schema["properties"].is_null() => {
                Type::Map(self.type_of(&schema["additionalProperties"]).into())
            }
            _ => panic!("give it a name: {schema}"),
        }
    }

    /// Of nothing but an object with these fields: what else a schema says
    /// would be lost.
    fn fields_of(&self, object: &Json, tag: Option<&str>) -> Vec<Field> {
        let others = ["$ref", "allOf", "anyOf", "oneOf", "patternProperties"];
        let is_closed = [&Json::Null, &json!(false)].contains(&&object["additionalProperties"]);
        let is_plain = object["type"] == "object" && is_closed;
        assert!(
            is_plain && others.iter().all(|other| object[other].is_null()),
            "neither fields nor names: {object}"
        );
        let given = object["required"].as_array();
        properties_of(object)
            .filter(|(key, _)| Some(key.as_str()) != tag)
            .map(|(key, schema)| {
                let is_whole = schema["is_whole"] == true;
                let is_given =
                    is_whole || given.is_some_and(|given| given.iter().any(|given| given == key));
                let mut ty = self.type_of(schema);
                if !is_given && !ty.is_nullable() {
                    ty = Type::Nullable(ty.into());
                }
                Field {
                    key: key.clone(),
                    ty,
                    is_given,
                    is_whole,
                    doc: doc_of(schema),
                }
            })
            .collect()
    }

    fn def_of(&self, schema: &Json) -> Def {
        let Some(variants) = schema["oneOf"].as_array() else {
            return match values_of(schema) {
                Some(values) => Def::Enum(values),
                None => Def::Class(self.fields_of(schema, None)),
            };
        };
        let is_alone = schema["properties"].is_null();
        assert!(is_alone, "fields beside a union: {schema}");
        if let Some(values) = variants.iter().map(values_of).collect::<Option<Vec<_>>>() {
            return Def::Enum(values.concat());
        }
        let tag = tag_of(&variants[0]);
        let variants = variants.iter().map(|variant| {
            if let Some(tag) = &tag {
                let name = variant["properties"][tag]["const"].as_str().unwrap();
                return (name.into(), self.fields_of(variant, Some(tag)));
            }
            let one = properties_of(variant).next();
            let (name, what) = one.unwrap_or_else(|| panic!("a union with {variant}"));
            let fields = match what.get("properties") {
                Some(_) => self.fields_of(what, None),
                None => vec![Field {
                    key: "value".into(),
                    ty: self.type_of(what),
                    is_given: true,
                    is_whole: true,
                    doc: String::new(),
                }],
            };
            (name.clone(), fields)
        });
        Def::Union(tag.clone(), variants.collect())
    }
}

impl Types {
    fn take(&mut self, ty: &Type, from: &Schemas, way: fn(&mut Written) -> &mut bool) {
        let name = match ty {
            Type::List(ty) | Type::Map(ty) | Type::Nullable(ty) => {
                return self.take(ty, from, way);
            }
            Type::Named(name) => name,
            _ => return,
        };
        let first = name.trim_end_matches(|c: char| c.is_ascii_digit());
        let is_only = first == name || !from.0.contains_key(first);
        assert!(is_only, "two types are called {first}: rename one");
        let written = self.0.entry(name.clone()).or_default();
        if std::mem::replace(way(written), true) {
            return;
        }
        let mut def = from.def_of(&from.0[name]);
        let doc = doc_of(&from.0[name]);
        let held = written.def.get_or_insert((def.clone(), doc));
        if let (Def::Class(held), Def::Class(fields)) = (&mut held.0, &mut def) {
            // One that only the host has to give, the app gives as well, null or not.
            for (held, field) in held.iter_mut().zip(fields) {
                held.is_given |= field.is_given;
                field.is_given = held.is_given;
            }
        }
        assert_eq!(held.0, def, "{name} differs between its two ways: make two");
        let fields = match def {
            Def::Class(fields) => fields,
            Def::Union(_, variants) => variants.into_iter().flat_map(|(_, all)| all).collect(),
            Def::Enum(_) => vec![],
        };
        for field in fields {
            self.take(&field.ty, from, way);
        }
    }

    fn command(&mut self, command: &str, params: &Type, answer: &Type, asked: &Schemas) -> String {
        let fields = match params {
            Type::Void => vec![],
            Type::Any => return call(command, answer, "JsonMap given", "given"),
            Type::Named(name) => match asked.def_of(&asked.0[name]) {
                Def::Class(fields) => fields,
                def => {
                    assert!(matches!(def, Def::Union(..)), "{name} is no object");
                    self.take(params, asked, |written| &mut written.is_sent);
                    return call(command, answer, &format!("{name} given"), "given.toJson()");
                }
            },
            other => panic!("{command} takes an object, not {other:?}"),
        };
        for field in &fields {
            self.take(&field.ty, asked, |written| &mut written.is_sent);
        }
        let given = parameters(&fields, |field| field.ty.dart() + " ");
        call(command, answer, &given, &sent(&fields, None))
    }
}

fn call(name: &str, answer: &Type, given: &str, params: &str) -> String {
    let (function, wire) = (camel(name), quoted(name));
    let (ty, read) = (answer.dart(), answer.reader());
    format!(
        "\n  static HostCall<{ty}> {function}({given}) =>\n      \
         (method: {wire}, params: {params}, decode: {read});\n"
    )
}

impl Written {
    fn dart(&self, name: &str) -> String {
        let (def, doc) = self.def.as_ref().unwrap();
        let no = format!("throw FormatException('{name}: $json')");
        let what = match def {
            Def::Class(fields) => {
                let mut within = body(name, fields);
                if let Some(json) = self.initial.as_deref().map(quoted) {
                    let read = format!("{name}.fromJson(json.decode({json}))");
                    within += &format!("\n  static final initial = {read};\n");
                }
                if self.is_read {
                    let read = read(fields);
                    within += &format!(
                        "\n  factory {name}.fromJson(Object? json) {{\n    \
                         final it = json! as JsonMap;\n    return {name}({read});\n  }}\n"
                    );
                }
                if self.is_sent {
                    within += &format!("\n  JsonMap toJson() => {};\n", sent(fields, None));
                }
                format!("final class {name} {{\n{within}}}\n")
            }
            Def::Enum(values) => {
                let named = |value: &String| format!("{}({})", camel(value), quoted(value));
                let values = joined(values.iter().map(named), ", ");
                format!(
                    "enum {name} {{\n  {values};\n\n  final String wire;\n\n  \
                     const {name}(this.wire);\n\n  \
                     factory {name}.fromJson(Object? json) => values.firstWhere(\n    \
                     (value) => value.wire == json,\n    orElse: () => {no},\n  );\n\n  \
                     String toJson() => wire;\n}}\n"
                )
            }
            Def::Union(tag, variants) => {
                let (mut cases, mut classes) = (String::new(), String::new());
                for (variant, fields) in variants {
                    let (class, wire) = (name.to_owned() + &pascal(variant), quoted(variant));
                    let (case, sent) = match tag.as_deref().map(quoted) {
                        Some(tag) => (
                            format!("final JsonMap it when it[{tag}] == {wire}"),
                            sent(fields, Some(format!("{tag}: {wire}"))),
                        ),
                        None => {
                            let is_whole = fields.iter().any(|field| field.is_whole);
                            let ty = if is_whole { "Object?" } else { "JsonMap" };
                            let sent = format!("{{{wire}: {}}}", sent(fields, None));
                            (format!("{{{wire}: final {ty} it}}"), sent)
                        }
                    };
                    let made = if fields.is_empty() { "const " } else { "" };
                    cases += &format!("    {case} => {made}{class}({}),\n", read(fields));
                    classes += &format!("\nfinal class {class} extends {name} {{\n");
                    classes += &body(&class, fields);
                    if self.is_sent {
                        classes += &format!("\n  @override\n  JsonMap toJson() => {sent};\n");
                    }
                    classes += "}\n";
                }
                let mut within = format!("  const {name}();\n");
                if self.is_read {
                    within += &format!(
                        "\n  factory {name}.fromJson(Object? json) => \
                         switch (json) {{\n{cases}    _ => {no},\n  }};\n"
                    );
                }
                if self.is_sent {
                    within += "\n  JsonMap toJson();\n";
                }
                format!("sealed class {name} {{\n{within}}}\n{classes}")
            }
        };
        format!("\n{}{what}", comment(doc, ""))
    }
}

impl Field {
    fn name(&self) -> String {
        camel(&self.key)
    }
}

impl Type {
    fn is_nullable(&self) -> bool {
        matches!(self, Type::Nullable(_) | Type::Any)
    }

    fn dart(&self) -> String {
        match self {
            Type::Void => "void".into(),
            Type::Plain(name) => (*name).into(),
            Type::Double => "double".into(),
            Type::Time => "DateTime".into(),
            Type::Error => "CoreMethodException".into(),
            Type::Any => "Object?".into(),
            Type::Named(name) => name.clone(),
            Type::List(ty) => format!("List<{}>", ty.dart()),
            Type::Map(ty) => format!("Map<String, {}>", ty.dart()),
            Type::Nullable(ty) => format!("{}?", ty.dart()),
        }
    }

    /// Of an `Object?`.
    fn read(&self, from: &str) -> String {
        let ty = self.dart();
        match self {
            Type::Void | Type::Any => from.into(),
            Type::Plain(_) => format!("{from} as {ty}"),
            Type::Double => format!("({from} as num).toDouble()"),
            Type::Time => format!("DateTime.fromMillisecondsSinceEpoch({from} as int)"),
            Type::Error => format!("CoreMethodException.fromError({from} as JsonMap)"),
            Type::Named(_) => format!("{ty}.fromJson({from})"),
            Type::List(of) => format!("[for (final it in {from} as List) {}]", of.read("it")),
            Type::Map(of) => {
                let value = of.read("it");
                format!("({from} as JsonMap).map((key, it) => MapEntry(key, {value}))")
            }
            Type::Nullable(of) => match &**of {
                Type::Plain(_) => format!("{from} as {ty}"),
                of => unless_null(from, &of.read("it")),
            },
        }
    }

    fn reader(&self) -> String {
        match self {
            Type::Void => "(_) {}".into(),
            Type::Named(name) => format!("{name}.fromJson"),
            ty => format!("(json) => {}", ty.read("json")),
        }
    }

    fn write(&self, from: &str) -> String {
        let each = match self {
            Type::Error => panic!("the app sends no error"),
            Type::Time => return format!("{from}.millisecondsSinceEpoch"),
            Type::Named(_) => return format!("{from}.toJson()"),
            Type::List(of) | Type::Map(of) | Type::Nullable(of) => of.write("it"),
            _ => return from.into(),
        };
        match self {
            _ if each == "it" => from.into(),
            Type::List(_) => format!("[for (final it in {from}) {each}]"),
            Type::Map(_) => format!("{from}.map((key, it) => MapEntry(key, {each}))"),
            _ => unless_null(from, &each),
        }
    }
}

fn unless_null(from: &str, then: &str) -> String {
    format!("switch ({from}) {{ null => null, final it => {then} }}")
}

/// Between the braces of a class: its fields, how it is made and what it equals.
fn body(name: &str, fields: &[Field]) -> String {
    if fields.is_empty() {
        return format!("  const {name}();\n");
    }
    let declared = fields.iter().map(|field| {
        let (doc, ty) = (comment(&field.doc, "  "), field.ty.dart());
        format!("{doc}  final {ty} {};\n", field.name())
    });
    let declared = joined(declared, "");
    let given = parameters(fields, |_| "this.".into());
    let names: Vec<_> = fields.iter().map(Field::name).collect();
    let (own, others) = (names.join(", "), names.join(", other."));
    format!(
        "{declared}\n  const {name}({given});\n\n  @override\n  \
         bool operator ==(Object other) =>\n      \
         other is {name} && _deep.equals([other.{others}], [{own}]);\n\n  \
         @override\n  int get hashCode => _deep.hash([{own}]);\n"
    )
}

/// Named ones, of which what may be left out or null need not be given.
fn parameters(fields: &[Field], before: impl Fn(&Field) -> String) -> String {
    let given = fields.iter().map(|field| {
        let required = if field.ty.is_nullable() {
            ""
        } else {
            "required "
        };
        format!("{required}{}{}", before(field), field.name())
    });
    match fields {
        [] => String::new(),
        _ => format!("{{{}}}", joined(given, ", ")),
    }
}

/// From what is called `it`.
fn read(fields: &[Field]) -> String {
    let read = fields.iter().map(|field| {
        let key = quoted(&field.key);
        // A cast finds the others missing by itself.
        let value = match field.is_given && field.ty.is_nullable() {
            _ if field.is_whole => "it".into(),
            true => format!("_given(it, {key})"),
            false => format!("it[{key}]"),
        };
        format!("{}: {}", field.name(), field.ty.read(&value))
    });
    joined(read, ", ")
}

fn sent(fields: &[Field], tag: Option<String>) -> String {
    let own = fields.iter().map(|field| {
        let (key, value) = (quoted(&field.key), field.ty.write(&field.name()));
        let null = if field.is_given { "" } else { "?" };
        match field.is_whole {
            true => format!("...{value}"),
            false => format!("{key}: {null}{value}"),
        }
    });
    let all = tag.into_iter().chain(own).collect::<Vec<_>>();
    match fields {
        [whole] if whole.is_whole => whole.ty.write("value"),
        _ if all.is_empty() => "const {}".into(),
        _ => format!("{{{}}}", all.join(", ")),
    }
}

fn properties_of(schema: &Json) -> impl Iterator<Item = (&String, &Json)> {
    schema["properties"].as_object().into_iter().flatten()
}

fn tag_of(variant: &Json) -> Option<String> {
    let tag = properties_of(variant).find(|(_, schema)| !schema["const"].is_null());
    tag.map(|(key, _)| key.clone())
}

/// Of a type that only says a name for any value.
fn is_any(schema: &Json) -> bool {
    let says = |key: &String| ["default", "description", "title"].contains(&key.as_str());
    match schema {
        Json::Object(all) => all.keys().all(says),
        schema => schema == true,
    }
}

fn values_of(schema: &Json) -> Option<Vec<String>> {
    let one = std::slice::from_ref(&schema["const"]);
    let values = schema["enum"].as_array().map_or(one, Vec::as_slice);
    values
        .iter()
        .map(|value| Some(value.as_str()?.to_owned()))
        .collect()
}

fn doc_of(schema: &Json) -> String {
    schema["description"].as_str().unwrap_or("").into()
}

fn comment(doc: &str, indent: &str) -> String {
    joined(doc.lines().map(|line| format!("{indent}/// {line}\n")), "")
}

fn joined(items: impl Iterator<Item = String>, by: &str) -> String {
    items.collect::<Vec<_>>().join(by)
}

fn quoted(text: &str) -> String {
    let escaped = text.replace('\\', "\\\\").replace('\'', "\\'");
    format!("'{}'", escaped.replace('$', "\\$").replace('\n', "\\n"))
}

fn pascal(name: &str) -> String {
    let words = name.split(['_', '-', '.']);
    joined(words.map(|word| word[..1].to_uppercase() + &word[1..]), "")
}

fn camel(name: &str) -> String {
    let name = pascal(name);
    let first = name[..1].to_lowercase() + &name[1..];
    match RESERVED.contains(&first.as_str()) {
        true => first + "_",
        false => first,
    }
}

mod tests {
    use std::collections::BTreeMap;
    use std::path::Path;
    use std::{env, fs};

    use concord_proto::ErrorObject;
    use schemars::JsonSchema;
    use serde::{Deserialize, Serialize};
    use serde_json::{json, Value as Json};

    use super::{dart, CommandSpec, StreamSpec, TopicSpec};
    use crate::engine::{
        app, app_update, backups, cli, delays, fetching, previews, probes, running, tailnet, trust,
    };
    use crate::handed::HANDED;
    use crate::mcp::FAULT;
    use crate::methods;
    use crate::passwords::PASSWORD;
    use crate::remembered::REMEMBERED;
    use crate::run::status;
    use crate::updates::downloads::{UPDATE_FAILURES, UPDATING};

    #[test]
    fn the_app_knows_the_interface() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"));
        let path = root.join("../../lib/host/generated/host_api.dart");
        let commands = [
            app::specs(),
            app_update::specs(),
            backups::specs(),
            cli::specs(),
            delays::specs(),
            fetching::specs(),
            methods::specs(),
            previews::specs(),
            probes::specs(),
            running::specs(),
            tailnet::specs(),
            trust::specs(),
        ];
        let topics = [
            app_update::topics(),
            backups::topics(),
            vec![FAULT.spec(), HANDED.spec()],
            probes::topics(),
            running::topics(),
            status::topics(),
            vec![PASSWORD.spec(), REMEMBERED.spec()],
            vec![UPDATING.spec(), UPDATE_FAILURES.spec()],
        ];
        let streams = [app::streams(), delays::streams()];
        let written = dart(&commands.concat(), &topics.concat(), &streams.concat());
        if env::var_os("UPDATE_STATE_SAMPLES").is_some() {
            fs::write(&path, &written).unwrap();
        }
        let held = fs::read_to_string(&path).unwrap_or_default();
        assert!(
            held == written,
            "the interface changed: run this again with UPDATE_STATE_SAMPLES=1"
        );
    }

    #[derive(Default, JsonSchema, Serialize)]
    struct State {
        /// Newest first.
        files: Option<Vec<Entry>>,
        is_open: bool,
        kind: Kind,
        fault: Option<ErrorObject>,
        port: Option<Port>,
        #[serde(skip_serializing_if = "Option::is_none")]
        note: Option<String>,
        #[serde(flatten)]
        stage: Stage,
    }

    #[derive(Default, JsonSchema, Serialize)]
    #[serde(tag = "at", rename_all = "snake_case")]
    enum Stage {
        #[default]
        Rest,
        #[expect(dead_code, reason = "only its shape is read")]
        Work { done: Option<u64> },
    }

    #[derive(JsonSchema, Serialize)]
    struct Entry {
        #[schemars(extend("format" = "unix-ms"))]
        time: Option<i64>,
        sizes: BTreeMap<String, u64>,
    }

    #[derive(Default, JsonSchema, Serialize)]
    #[serde(rename_all = "snake_case")]
    enum Kind {
        #[default]
        Default,
        /// With words of its own.
        #[expect(dead_code, reason = "only its name is read")]
        InUse,
    }

    #[derive(JsonSchema, Serialize)]
    struct Port(Json);

    #[derive(Deserialize, JsonSchema)]
    #[expect(dead_code, reason = "only its shape is read")]
    struct Asked {
        source: Source,
        named: Named,
        #[serde(default)]
        quiet: bool,
    }

    #[derive(Deserialize, JsonSchema)]
    #[serde(rename_all = "snake_case")]
    #[expect(dead_code, reason = "only its shape is read")]
    enum Source {
        Archive { all: bool },
        Rows(Json),
    }

    #[derive(Deserialize, JsonSchema)]
    #[serde(tag = "kind", content = "id", rename_all = "snake_case")]
    #[expect(dead_code, reason = "only its shape is read")]
    enum Named {
        Profile(i64),
        Geo(String),
    }

    #[derive(JsonSchema, Serialize)]
    struct Moved {
        place: (u64, Option<String>),
        #[serde(flatten)]
        how: How,
    }

    #[derive(JsonSchema, Serialize)]
    #[serde(rename_all = "snake_case")]
    #[expect(dead_code, reason = "only its shape is read")]
    enum How {
        By { steps: u64 },
        To(String),
    }

    fn answered<T: JsonSchema>() -> String {
        let command = CommandSpec {
            name: "sample.tell",
            params: |all| all.subschema_for::<()>(),
            answer: |all| all.subschema_for::<T>(),
        };
        dart(&[command], &[], &[])
    }

    #[test]
    #[should_panic(expected = "neither fields nor names")]
    fn a_number_with_a_name_is_refused() {
        #[derive(JsonSchema)]
        #[expect(dead_code, reason = "only its shape is read")]
        struct Id(i64);
        answered::<Id>();
    }

    #[test]
    #[should_panic(expected = "neither fields nor names")]
    fn a_union_without_names_is_refused() {
        #[derive(JsonSchema, Serialize)]
        #[serde(untagged)]
        #[expect(dead_code, reason = "only its shape is read")]
        enum Either {
            Number(i64),
            Text(String),
        }
        answered::<Either>();
    }

    #[test]
    #[should_panic(expected = "neither fields nor names")]
    fn a_union_without_names_among_fields_is_refused() {
        #[derive(JsonSchema, Serialize)]
        struct Mixed {
            is_open: bool,
            #[serde(flatten)]
            what: What,
        }
        #[derive(JsonSchema, Serialize)]
        #[expect(dead_code, reason = "only its shape is read")]
        #[serde(untagged)]
        enum What {
            Profile { id: i64 },
            Geo { name: String },
        }
        answered::<Mixed>();
    }

    #[test]
    #[should_panic(expected = "two types are called StateAt")]
    fn a_union_among_fields_takes_no_name_there_is() {
        #[derive(JsonSchema, Serialize)]
        struct StateAt {
            place: u64,
        }
        #[derive(JsonSchema, Serialize)]
        struct Both {
            state: State,
            at: StateAt,
        }
        answered::<Both>();
    }

    #[test]
    fn types_become_dart() {
        let commands = [
            CommandSpec {
                name: "sample.ask_it",
                params: |all| all.subschema_for::<Asked>(),
                answer: |all| all.subschema_for::<Vec<Entry>>(),
            },
            CommandSpec {
                name: "sample.name",
                params: |all| all.subschema_for::<Named>(),
                answer: |all| all.subschema_for::<()>(),
            },
        ];
        let topics = [TopicSpec {
            name: "sample_state",
            value: |all| all.subschema_for::<State>(),
            initial: Some(json!(State::default())),
        }];
        let streams = [StreamSpec {
            name: "sample.watch",
            snapshot: |all| all.subschema_for::<()>(),
            event: |all| all.subschema_for::<Moved>(),
        }];
        let written = dart(&commands, &topics, &streams);
        for line in [
            "final sampleStateTopic = HostTopic<State>('sample_state', State.fromJson);",
            "final HostStream<void, Moved> sampleWatch =\n    (method: 'sample.watch', snapshot: (_) {}, event: Moved.fromJson);",
            "place: [for (final it in it['place'] as List) it], what: MovedWhat.fromJson(it)",
            "{'to': final Object? it} => MovedWhatTo(value: it as String),",
            "static HostCall<List<Entry>> sampleAskIt({required Source source, required Named named, bool? quiet}) =>",
            "params: {'source': source.toJson(), 'named': named.toJson(), 'quiet': ?quiet}",
            "decode: (json) => [for (final it in json as List) Entry.fromJson(it)]",
            "static HostCall<void> sampleName(Named given) =>",
            "(method: 'sample.name', params: given.toJson(), decode: (_) {});",
            r#"static final initial = State.fromJson(json.decode('{"files":null,"is_open":false,"kind":"default","fault":null,"port":null,"at":"rest"}'));"#,
            "  /// Newest first.\n  final List<Entry>? files;",
            "_deep.equals([other.files, other.isOpen,",
            "files: switch (_given(it, 'files')) { null => null, final it => [for (final it in it as List) Entry.fromJson(it)] }",
            "port: _given(it, 'port'), note: it['note'] as String?",
            "final StateAt at;",
            "at: StateAt.fromJson(it)",
            "final JsonMap it when it['at'] == 'work' => StateAtWork(done: _given(it, 'done') as int?),",
            "DateTime.fromMillisecondsSinceEpoch(it as int)",
            "default_('default'), inUse('in_use');",
            "JsonMap toJson() => {'archive': {'all': all}};",
            "JsonMap toJson() => {'rows': value};",
            "JsonMap toJson() => {'kind': 'geo', 'id': id};",
        ] {
            assert!(written.contains(line), "{line}\n--- is not in\n{written}");
        }
        assert!(!written.contains("ErrorData"), "{written}");
    }
}
