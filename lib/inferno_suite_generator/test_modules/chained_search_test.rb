# frozen_string_literal: true

require_relative "../core/search_test_properties"
require_relative "search_test"

module InfernoSuiteGenerator
  module ChainedSearchTest
    extend Forwardable
    include SearchTest

    def_delegators "self.class", :metadata, :provenance_metadata, :properties
    def_delegators "properties",
                   :resource_type,
                   :search_param_names,
                   :attr_paths,
                   :target_identifier

    def extract_target_resource_from_chained_search_parameter(search_param)
      search_param.split(":").second.split(".").first
    end

    def get_resources_identifier(resources, target_identifier)
      if target_identifier
        resources.map do |r|
          r.identifier.filter { |idnt| idnt.system == target_identifier[:url] }
        end.flatten
      else
        resources.map(&:identifier).flatten
      end
    end

    def all_chain_identifier_values(patient_id_list, all_resources, chain_target, target_identifier)
      patient_id_list.map do |patient_id|
        next unless !all_resources.nil? && all_resources.include?(patient_id)

        resource_identifiers = get_resources_identifier(
          all_resources[patient_id].filter { |r| r.resourceType == chain_target },
          target_identifier
        )
        resource_identifiers.map do |identifier|
          { patient_id:, identifier: }
        end
      end.flatten
    end

    # Scratch keys that may hold the resources a chained search draws its identifiers from.
    #
    # Chained parameters are written as "<param>:<TargetType>.<element>", so the type being chained
    # to is whatever the search parameter names, and resource scratch is keyed by type. Two naming
    # conventions are in play and they only agree for single-word types: a generated test declares
    # its own scratch in snake_case (:practitioner_role_resources), while find_include_resources
    # keys included resources by downcase (:practitionerrole_resources). Both are checked rather
    # than guessing, since a chain target can be populated by either path.
    #
    # This used to be hardcoded to :patient_resources, which is right for a chain onto Patient and
    # empty for every other target, producing a test that could never find a candidate.
    def chain_target_scratch_keys(chain_target)
      [:"#{chain_target.underscore}_resources", :"#{chain_target.downcase}_resources"].uniq
    end

    def chain_target_resources(chain_target)
      chain_target_scratch_keys(chain_target).filter_map { |key| scratch[key] }.first
    end

    # Patient ids this test's group found resources for in its earlier searches, read from the
    # group's own scratch (keyed by patient id, beside the :all and :contained totals). nil when
    # that is unknown: the test has no group scratch, or none of the group's searches ran (a
    # single test run on its own), in which case every candidate is still tried.
    def patients_with_group_resources
      return nil unless respond_to?(:scratch_resources)

      patient_ids = scratch_resources.filter_map do |key, resources|
        key if key.is_a?(String) && resources.present?
      end
      patient_ids.empty? ? nil : patient_ids
    end

    # A chain onto Patient can only return this group's resources for a patient that has some.
    # Searching by the identifier of a patient the group found nothing for is bound to come back
    # empty, and an empty result from a correct server is not a failure. Keep the candidates
    # whose patient the group has resources for; when the group's resources are unknown, keep
    # them all.
    def candidates_with_group_resources(candidates, chain_target)
      return candidates unless chain_target == "Patient"

      with_resources = patients_with_group_resources
      return candidates if with_resources.nil?

      candidates.select { |candidate| with_resources.include?(candidate[:patient_id]) }
    end

    def run_chain_search_test
      chain_target = extract_target_resource_from_chained_search_parameter(search_param_names[0])

      run_chain_search_test_clean(
        search_param_names[0],
        patient_id_list,
        chain_target_resources(chain_target),
        attr_paths,
        target_identifier
      )
    end

    def pick_identifier_to_test(patient_id_list, all_patients_resources, search_param, target_identifier)
      all_chain_identifier_values(
        patient_id_list,
        all_patients_resources,
        extract_target_resource_from_chained_search_parameter(search_param),
        target_identifier
      ).sample
    end

    def returned_resources_is_valid?(resources_returned, identifier_to_test, attr_paths)
      existing_values = resources_returned.map do |rr|
        attr_paths.map do |attr_path|
          resolve_path(rr, attr_path).first.reference.split("/").second
        end
      end.flatten.compact.uniq

      existing_values.include? identifier_to_test[:patient_id]
    end

    def run_chain_search_test_clean(search_param, patient_id_list, all_patients_resources, attr_paths,
                                    target_identifier)
      passed = false

      chain_target = extract_target_resource_from_chained_search_parameter(search_param)

      identifiers_to_test = all_chain_identifier_values(
        patient_id_list,
        all_patients_resources,
        chain_target,
        target_identifier
      )

      # Without a candidate identifier there is nothing to search on, so no request is made. The
      # assertion below describes a response, so reporting it here would blame the server for a
      # result it was never asked to produce. Skip instead, as the search tests do when their
      # prerequisite data is missing, and say which resource was missing. Not omit: that reads
      # as "not applicable", and the test is applicable, it just had nothing to search with.
      if identifiers_to_test.compact.empty?
        skip "No #{chain_target} resource with a usable identifier was available to build the " \
             "#{search_param} search. Nothing was requested from the server."
      end

      candidates = candidates_with_group_resources(identifiers_to_test.compact, chain_target)
      if candidates.empty?
        patients = identifiers_to_test.compact.map { |candidate| candidate[:patient_id] }.uniq.join(", ")
        skip "None of the patients with a usable #{chain_target} identifier (#{patients}) had " \
             "#{resource_type} resources in this group's earlier searches, so a #{search_param} " \
             "search by their identifier could not return one. Nothing was requested from the server."
      end
      identifiers_to_test = candidates

      identifiers_to_test.each do |identifier_to_test|
        next if identifier_to_test.nil?

        search_and_check_response({ search_param => "#{identifier_to_test[:identifier].system}|#{identifier_to_test[:identifier].value}" })
        result = returned_resources_is_valid?(fetch_all_bundled_resources.select do |resource|
                                                resource.resourceType == resource_type
                                              end, identifier_to_test, attr_paths)
        next unless result

        passed = true
        break
      end

      assert passed, "There is no reference to the target resource in the returned result"
    end
  end
end
