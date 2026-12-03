require 'minitest/autorun'
require 'yaml'

class CodeartifactLoginTest < Minitest::Test
  WORKFLOWS = {
    'build' => 'Build',
    'deploy' => 'Deploy'
  }.freeze

  def workflows
    WORKFLOWS.map do |file, job|
      workflow = YAML.load_file(File.join(__dir__, '..', '.github', 'workflows', "#{file}.yml"))
      [file, workflow, workflow.fetch('jobs').fetch(job).fetch('steps')]
    end
  end

  def test_workflows_always_use_codeartifact_and_only_iona_tokens
    workflows.each do |file, workflow, steps|
      call = workflow.fetch(true).fetch('workflow_call')
      refute_includes call.fetch('inputs').keys, 'codeartifact-only'
      refute_includes call.fetch('secrets').keys, 'NPM_ACCESS_TOKEN'
      assert_equal false, call.fetch('secrets').fetch('IONA_GITHUB_TOKEN').fetch('required')
      refute_includes call.fetch('secrets').keys, 'GITHUB_TOKEN'
      assert_equal false, call.fetch('secrets').fetch('IONA_GITHUB_PLATFORM_TOKEN').fetch('required')
      refute steps.any? { |step| step['name'] == 'Validate npm configuration' }
      refute steps.any? { |step| step['name'] == 'Prepare .npmrc' }
      login = steps.find { |step| step['name'] == 'Log in to CodeArtifact' }
      refute login.key?('if')
      assert_equal '.npmrc', login.fetch('with').fetch('npmrc-path')
      cleanup = steps.find { |step| step['name'] == 'Remove npm credentials' }
      assert_equal 'always()', cleanup.fetch('if')
      command = steps.find { |step| step['name'].start_with?('Run ') }
      assert_equal '${{ secrets.IONA_GITHUB_PLATFORM_TOKEN || secrets.IONA_GITHUB_TOKEN }}',
                   command.fetch('with').fetch('github-token')
      refute_includes File.read(File.join(__dir__, '..', '.github', 'workflows', "#{file}.yml")),
                      'NPM_ACCESS_TOKEN'
    end
  end

  def test_samples_use_codeartifact_without_legacy_credentials
    Dir.glob(File.join(__dir__, '..', 'samples', '*.yml')).each do |file|
      source = File.read(file)
      refute_match(/NPM_ACCESS_TOKEN|codeartifact-only|CODEARTIFACT_ONLY|npm\.pkg\.github\.com/, source)

      workflow = YAML.load_file(file)
      workflow.fetch('jobs', {}).each_value do |job|
        next unless job.fetch('steps', []).any? { |step| step['uses'].to_s.include?('codeartifact-login@') }

        assert_equal 'write', job.fetch('permissions').fetch('id-token')
        assert job.fetch('steps').any? { |step| step['name'] == 'Remove npm credentials' && step['if'] == 'always()' }
      end
    end
  end
end
