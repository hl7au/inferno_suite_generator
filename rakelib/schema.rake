# frozen_string_literal: true

require_relative "config_schema_readme"

README_PATH = File.expand_path("../README.md", __dir__)

namespace :schema do
  desc "Write the README configuration reference from schema/config.schema.json"
  task :readme do
    File.write(README_PATH, ConfigSchemaReadme.replace(File.read(README_PATH)))
  end

  desc "Fail when the README configuration reference differs from schema/config.schema.json"
  task :check do
    next if ConfigSchemaReadme.section(File.read(README_PATH)) == ConfigSchemaReadme.render

    abort "README.md configuration reference is out of date: run rake schema:readme"
  end
end

Rake::Task[:test].enhance(["schema:check"])
