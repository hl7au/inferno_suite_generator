# frozen_string_literal: true

require "json"

# Renders the README configuration key reference from schema/config.schema.json.
module ConfigSchemaReadme
  SCHEMA = JSON.parse(File.read(File.expand_path("../schema/config.schema.json", __dir__)))
  MARKERS = /(<!-- config-schema:start -->\n)(.*?)(<!-- config-schema:end -->)/m

  module_function

  def render
    lines = SCHEMA["properties"].except("$schema").flat_map { |key, node| entry([key, node, nil], "") }
    "#{lines.join("\n")}\n"
  end

  def section(readme)
    readme[MARKERS, 2] || raise(ArgumentError, "README.md has no config-schema start and end markers")
  end

  def replace(readme)
    section(readme)
    readme.sub(MARKERS) { "#{::Regexp.last_match(1)}#{render}#{::Regexp.last_match(3)}" }
  end

  def entry(item, indent)
    key, node, flag = item
    node = resolve(node)
    examples = node["examples"]
    [
      "#{indent}- **#{key}** (#{summary(node, flag)}): #{escape(node["description"])}",
      ("#{indent}  - Example: #{code(examples.first)}" if examples),
      *children(node).flat_map { |child| entry(child, "#{indent}  ") }
    ].compact
  end

  def children(node)
    node = resolve(node["items"]) while node["type"] == "array"
    patterns = (node["patternProperties"] || {}).map { |pattern, child| ["keys matching `#{pattern}`", child, nil] }
    named_entries(node) + patterns + map_entry(node)
  end

  def named_entries(node)
    required = node["required"] || []
    (node["properties"] || {}).map { |key, child| [key, child, ("required" if required.include?(key))] }
  end

  def map_entry(node)
    value = node["additionalProperties"]
    return [] unless value.is_a?(Hash)

    key = node["propertyNames"]
    [[escape("<#{key["title"]}>"), with_key_note(resolve(value), key), nil]]
  end

  def with_key_note(value, key)
    value.merge("description" => "#{value["description"]} Key: #{key["description"]}")
  end

  def summary(node, flag)
    enum = enum_of(node)
    [
      type_label(node),
      flag,
      ("always #{code(node["const"])}" if node.key?("const")),
      ("one of: #{enum.map { |value| code(value) }.join(", ")}" if enum),
      ("default: #{code(node["default"])}" if node.key?("default"))
    ].compact.join(", ")
  end

  def enum_of(node)
    node = resolve(node)
    node["enum"] || [node["items"], *node["oneOf"]].compact.filter_map { |child| enum_of(child) }.first
  end

  def type_label(node)
    node = resolve(node)
    type = node["type"]
    return "array of #{type_label(node["items"])}" if type == "array"

    node["oneOf"]&.map { |option| type_label(option) }&.join(" or ") || type || "any"
  end

  def resolve(node)
    ref = node["$ref"]
    return node unless ref

    resolve(SCHEMA.dig(*ref.delete_prefix("#/").split("/"))).merge(node.except("$ref"))
  end

  def code(value)
    "`#{JSON.generate(value)}`"
  end

  def escape(text)
    text.gsub("<", "\\<")
  end
end
