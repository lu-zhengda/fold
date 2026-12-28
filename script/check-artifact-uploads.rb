require "yaml"

errors = []
Dir.glob(".github/workflows/*.{yaml,yml}").each do |file|
  workflow = YAML.safe_load(File.read(file), aliases: true)
  workflow.fetch("jobs").each do |job, config|
    config.fetch("steps", []).each_with_index do |step, index|
      next unless step["uses"].to_s.downcase.start_with?("actions/upload-artifact@")

      inputs = step.fetch("with", {})
      location = "#{file}: #{job} step #{index + 1}"
      unless inputs["retention-days"].to_s.match?(/\A[1-7]\z/)
        errors << "#{location} must set retention-days to 1–7"
      end

      if file == ".github/workflows/release-publish.yml" && job == "build" &&
         inputs["name"] == 'fold-${{ inputs.tag }}'
        unless step.fetch("continue-on-error", false) == false
          errors << "#{location} must fail if the release upload fails"
        end
      elsif step["continue-on-error"] != true
        errors << "#{location} must set continue-on-error: true"
      end
    end
  end
end

abort errors.join("\n") unless errors.empty?
