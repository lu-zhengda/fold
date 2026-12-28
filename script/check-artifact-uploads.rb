require "yaml"

Dir.chdir(File.expand_path("..", __dir__))
workflows = Dir.glob(".github/workflows/*.{yaml,yml}")
abort "No workflows found in .github/workflows" if workflows.empty?

release_file = ".github/workflows/release-publish.yml"
release_name = 'fold-${{ inputs.tag }}'
upload_actions = %w[actions/upload-artifact actions/upload-artifact/merge actions/upload-pages-artifact]
errors = []
release_found = false

def action(step)
  step["uses"].to_s.split("@", 2).first.to_s.downcase
end

composites = Dir.glob(".github/actions/**/action.{yaml,yml}")
(workflows + composites).each do |file|
  document = YAML.safe_load(File.read(file), aliases: true) || {}
  jobs = document["jobs"] || {}
  if composites.include?(file)
    runs = document["runs"] || {}
    next unless runs["using"] == "composite"
    jobs = { "composite" => runs }
  end

  jobs.each do |job, config|
    steps = config["steps"] || []
    release_step = nil
    if file == release_file && job == "build"
      release_step = steps.find do |step|
        action(step) == "actions/upload-artifact" && step.dig("with", "name") == release_name
      end
      next unless release_step
      release_found = true
      unless config.fetch("continue-on-error", false) == false
        errors << "#{file}: build must fail if the release upload fails"
      end
    end

    steps.each_with_index do |step, index|
      next unless upload_actions.include?(action(step))

      location = "#{file}: #{job} step #{index + 1}"
      unless step.dig("with", "retention-days").to_s.match?(/\A[1-7]\z/)
        errors << "#{location} must set retention-days to 1–7"
      end

      if step.equal?(release_step)
        unless step.fetch("continue-on-error", false) == false
          errors << "#{location} must fail if the release upload fails"
        end
      elsif step["continue-on-error"] != true
        errors << "#{location} must set continue-on-error: true"
      end
    end
  end
end

errors << "#{release_file}: build is missing the required upload #{release_name}" unless release_found
abort errors.join("\n") unless errors.empty?
