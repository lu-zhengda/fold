require "fileutils"
require "open3"
require "tmpdir"

def check(*expected)
  output, status = Open3.capture2e(RbConfig.ruby, "repo/script/check-artifact-uploads.rb")
  unless status.success? == expected.empty? && expected.all? { |message| output.include?(message) }
    abort "Expected #{expected.empty? ? 'success' : expected.inspect}, got #{output.inspect}"
  end
  output
end

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    FileUtils.mkdir_p("repo/script")
    FileUtils.cp(File.join(__dir__, "check-artifact-uploads.rb"), "repo/script")
    check("No workflows found")

    FileUtils.mkdir_p("repo/.github/workflows")
    release = "repo/.github/workflows/release-publish.yml"
    build = <<~'YAML'
      jobs:
        build:
          steps:
            - uses: actions/upload-artifact@test
              with:
                name: fold-${{ inputs.tag }}
                retention-days: 1
    YAML
    File.write(release, build.sub("build:", "build:\n    continue-on-error: true"))
    check("build must fail")
    File.write(release, build.sub("with:", "continue-on-error: true\n        with:"))
    check("step 1 must fail")
    File.write(release, build.sub("fold-", "renamed-"))
    abort "Release misclassified" if check("missing the required upload").include?("must set continue-on-error")
    File.write(release, build)

    workflow = "repo/.github/workflows/test.yaml"
    File.write(workflow, "jobs:\n  test:\n    steps:\n")
    check
    File.write(workflow, "jobs:\n  test:\n    steps:\n      - uses: actions/upload-artifact@test\n        with:\n")
    check("must set retention-days", "must set continue-on-error")

    File.delete(workflow)
    folder = "repo/.github/actions/nested/report"
    FileUtils.mkdir_p(folder)
    %w[upload-artifact upload-artifact/merge upload-pages-artifact].each do |action|
      path = "#{folder}/action.yaml"
      composite = <<~YAML
        runs:
          using: composite
          steps:
            - uses: actions/#{action}@test
              continue-on-error: true
              with:
                retention-days: 7
      YAML
      File.write(path, composite.sub("true", "false"))
      check("action.yaml", "must set continue-on-error")
      File.write(path, composite.sub("days: 7", "days: 8"))
      check("action.yaml", "must set retention-days")
      File.write(path, composite)
      check
    end
  end
end
puts "PASS artifact upload policy"
