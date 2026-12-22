import Vivace

/// Representative Vivace CLI shared by integration test suites.
enum FixtureApp {
  enum ColorMode: String, CaseIterable, Decodable {
    case auto, always, never
  }

  enum ProjectTemplate: String, CaseIterable, Decodable {
    case application, library, service
  }

  enum DeploymentStrategy: String, CaseIterable, Decodable {
    case rolling, canary
    case blueGreen = "blue_green"
  }

  enum LogLevel: String, CaseIterable, Decodable {
    case trace, debug, info, warn, err
  }

  enum OutputFormat: String, CaseIterable, Decodable {
    case text, json, yaml
  }

  static let rootExamples: [CLIExample] = [
    CLIExample(
      description: "Create a service project with verbose output.",
      command: "vivace --verbose project init api --template service"
    ),
    CLIExample(
      description: "Deploy two artifacts using a canary rollout.",
      command: "vivace deploy production api.tar worker.tar --strategy canary --parallelism 2"
    ),
  ]

  static let deployVariableHelp = KeyValueHelp(
    keys: [
      KeyValueKeyMeta(
        name: "feature",
        defaultValue: "disabled",
        summary: "Toggle a named feature for this deployment.",
        description:
          "Feature switches are applied after the selected deployment strategy is configured.",
        group: "Feature switches"
      ),
      KeyValueKeyMeta(
        name: "telemetry",
        defaultValue: "enabled",
        summary: "Enable or disable telemetry collection.",
        group: "Runtime"
      ),
      KeyValueKeyMeta(
        name: "maintenance",
        defaultValue: "disabled",
        summary: "Put the service in maintenance mode during rollout.",
        group: "Runtime"
      ),
    ],
    values: [
      KeyValueValueMeta(name: "enabled", summary: "Enable the setting."),
      KeyValueValueMeta(name: "disabled", summary: "Disable the setting."),
    ],
    overrideBehaviorNote: "Repeat a key to override an earlier value; the final occurrence wins.",
    examples: [
      CLIExample(
        description: "Disable telemetry for a canary deployment.",
        command: "vivace deploy staging --variable telemetry=disabled --strategy canary"
      )
    ]
  )

  static func make() throws -> App {
    let app = App(
      AppOptions(
        name: "vivace",
        displayName: "Vivace Forge",
        tagline: "A reference CLI for shipping project workspaces.",
        brief: "Manage projects, releases, and operational tasks.",
        description:
          "Vivace Forge is a realistic sample application used to exercise a full command tree. "
          + "It models project setup, release workflows, configuration, and runtime inspection.",
        version: "1.0.0",
        authorName: .custom("Vivace Contributors"),
        authorEmail: .custom("maintainers@example.com"),
        sourceDate: "2026-08-19",
        commit: "sample",
        branch: "e2e"
      )
    )

    let root = app.root
    root.examples = rootExamples
    root.setHelpOnEmptyArgs(true)
    root.addGroup(id: "workspace", title: "Workspace commands")
    root.addGroup(id: "delivery", title: "Delivery commands")
    root.addGroup(id: "operations", title: "Operational commands")

    try addGlobalFlags(to: root)
    try addProjectCommands(to: root)
    try addDeliveryCommands(to: root)
    try addOperationalCommands(to: root)
    try addHiddenCommands(to: root)
    return app
  }

  private static func addGlobalFlags(to root: Command) throws {
    try root.addFlag(
      Bool.self,
      name: "verbose",
      short: "v",
      brief: "Print detailed progress information.",
      description:
        "Enable verbose progress messages for every command in the selected command path.",
      persistent: true,
      default: false,
      examples: [
        CLIExample(
          description: "Show deployment progress.",
          command: "vivace --verbose deploy staging"
        )
      ]
    )
    try root.addFlag(
      ColorMode.self,
      name: "color",
      brief: "Control terminal color output.",
      description: "Choose automatic color detection, force color, or disable color entirely.",
      persistent: true,
      default: .auto,
      allowedValuesStyle: .comma
    )
    try root.addFlag(
      String?.self,
      name: "config",
      short: "c",
      brief: "Load configuration from a specific file.",
      description: "Override the default project configuration discovery path.",
      persistent: true,
      valueHint: "PATH"
    )
    try root.addFlag(
      [String].self,
      name: "label",
      short: "l",
      brief: "Attach a repeatable label to the operation.",
      description: "Labels are free-form and are forwarded to project and deployment integrations.",
      persistent: true,
      valueHint: "NAME"
    )
    try root.addFlag(
      [KeyValuePair].self,
      name: "define",
      short: "D",
      brief: "Set a free-form build definition.",
      description:
        "Each definition must use KEY=VALUE syntax. Definitions are not restricted to a fixed key set.",
      persistent: true,
      keyMetavar: "KEY",
      valueMetavar: "VALUE"
    )
  }

  private static func addProjectCommands(to root: Command) throws {
    let project = try root.addSubcommand(
      name: "project",
      brief: "Create, inspect, and list projects.",
      description:
        "Project commands manage local workspace metadata without contacting a deployment environment.",
      examples: [
        CLIExample(
          description: "Inspect a project in JSON form.",
          command: "vivace project inspect api --output json"
        )
      ],
      groupId: "workspace"
    )
    project.addAlias("projects")
    project.setHelpOnEmptyArgs(true)

    let initCmd = try project.addSubcommand(
      name: "init",
      brief: "Create a new project workspace.",
      description:
        "Initialize a project directory from a template and optionally prepare Git metadata."
    )
    try initCmd.addPositional(
      Positional(
        name: "directory",
        brief: "Directory where the project is created.",
        required: true,
        completion: CompletionMetadata(
          nu: NuCompleter(name: "complete-project-directory", body: "ls | get name")
        )
      )
    )
    try initCmd.addFlag(
      ProjectTemplate.self,
      name: "template",
      short: "t",
      brief: "Project template to initialize.",
      description: "Templates select the initial module layout and recommended command set.",
      default: .application,
      allowedValuesStyle: .bulletList
    )
    try initCmd.addFlag(
      Bool.self,
      name: "git",
      brief: "Initialize a Git repository.",
      description: "Use --no-git when the project will be placed inside an existing repository.",
      negatable: true,
      default: true
    )
    try initCmd.addFlag(
      [String].self,
      name: "module",
      short: "m",
      brief: "Add a repeatable starter module.",
      valueHint: "NAME"
    )

    let inspect = try project.addSubcommand(
      name: "inspect",
      brief: "Show the resolved project configuration.",
      description:
        "Inspect renders the configuration after defaults, files, and command-line overrides are combined."
    )
    try inspect.addPositional(
      Positional(name: "project", brief: "Project name or path.", required: true)
    )
    try inspect.addFlag(
      OutputFormat.self,
      name: "output",
      short: "o",
      brief: "Select the inspection output format.",
      default: .text
    )
    try inspect.addFlag(
      Bool.self,
      name: "resolved",
      brief: "Include inherited and defaulted settings.",
      default: false
    )

    let list = try project.addSubcommand(
      name: "list",
      brief: "List projects in the current workspace.",
      description: "Filter projects by repeatable tags and choose a bounded result set."
    )
    try list.addFlag(
      [String].self,
      name: "tag",
      short: "t",
      brief: "Filter by a repeatable project tag.",
      valueHint: "TAG"
    )
    try list.addFlag(
      Int64.self,
      name: "limit",
      brief: "Maximum number of projects to return.",
      default: 25,
      valueHint: "COUNT"
    )
  }

  private static func addDeliveryCommands(to root: Command) throws {
    let deploy = try root.addSubcommand(
      name: "deploy",
      brief: "Deploy one or more project artifacts.",
      description:
        "Deploy uses an explicit environment, rollout strategy, and optional runtime settings.",
      examples: [
        CLIExample(
          description: "Perform a dry-run deployment with a feature override.",
          command: "vivace deploy staging api.tar --dry-run --variable feature=enabled"
        )
      ],
      groupId: "delivery"
    )
    deploy.addAlias("release")
    try deploy.addPositional(
      Positional(
        name: "environment",
        brief: "Target environment.",
        required: true,
        allowedValues: ["development", "staging", "production"],
        allowedValuesStyle: .bulletList,
        allowedValueLabels: ["Local development", "Pre-production", "Live production"]
      )
    )
    try deploy.addPositional(
      Positional(
        name: "artifacts",
        brief: "Artifact files to deploy.",
        variadic: true
      )
    )
    deploy.setPositionalBounds(min: 1, max: 5)
    try deploy.addFlag(
      DeploymentStrategy.self,
      name: "strategy",
      short: "s",
      brief: "Rollout strategy.",
      description:
        "Canary and blue-green deployments introduce additional validation before traffic is switched.",
      default: .rolling,
      allowedValuesStyle: .bulletList
    )
    try deploy.addFlag(
      Int64.self,
      name: "parallelism",
      short: "p",
      brief: "Maximum concurrent deployment workers.",
      default: 1,
      valueHint: "COUNT"
    )
    try deploy.addFlag(
      Double.self,
      name: "timeout",
      brief: "Per-artifact timeout in seconds.",
      default: 30.0,
      valueHint: "SECONDS"
    )
    try deploy.addFlag(
      String?.self,
      name: "region",
      short: "r",
      brief: "Optional deployment region.",
      valueHint: "REGION",
      allowedValues: ["us-east", "us-west", "eu-central", "ap-southeast"],
      allowedValuesStyle: .bulletList
    )
    try deploy.addFlag(
      Bool.self,
      name: "wait",
      brief: "Wait for the rollout to become healthy.",
      negatable: true,
      default: true
    )
    try deploy.addFlag(Bool.self, name: "dry-run", brief: "Plan the rollout without applying it.")
    try deploy.addFlag(Bool.self, name: "force", brief: "Apply despite an existing active rollout.")
    deploy.addMutuallyExclusive(["dry-run", "force"])
    try deploy.addFlag(
      [KeyValuePair].self,
      name: "variable",
      short: "E",
      brief: "Set a constrained deployment variable.",
      description: "Variables are validated before the deployment hook executes.",
      allowedKeys: ["feature", "telemetry", "maintenance"],
      allowedValues: ["enabled", "disabled"],
      keyMetavar: "SETTING",
      valueMetavar: "STATE",
      keyValueHelp: deployVariableHelp
    )

    let publish = try root.addSubcommand(
      name: "publish",
      brief: "Publish a release manifest.",
      description: "Publish demonstrates required value flags and command-specific credentials.",
      groupId: "delivery"
    )
    try publish.addPositional(
      Positional(name: "manifest", brief: "Release manifest to publish.", required: true)
    )
    try publish.addFlag(
      String.self,
      name: "token",
      short: "T",
      brief: "Publishing credential.",
      description: "A token is required even when publishing to a development registry.",
      required: true,
      valueHint: "TOKEN"
    )
    try publish.addFlag(
      Bool.self,
      name: "signed",
      brief: "Require a signed manifest.",
      negatable: true,
      default: true
    )
  }

  private static func addOperationalCommands(to root: Command) throws {
    let logs = try root.addSubcommand(
      name: "logs",
      brief: "Stream or query service logs.",
      description:
        "Logs accepts service names and exposes filters commonly used during deployment investigations.",
      groupId: "operations"
    )
    try logs.addPositional(
      Positional(
        name: "service",
        brief: "Service whose logs should be queried.",
        required: true,
        allowedValues: ["api", "worker", "web"],
        allowedValuesStyle: .comma
      )
    )
    try logs.addFlag(
      LogLevel.self,
      name: "level",
      brief: "Minimum log level to return.",
      default: .info
    )
    try logs.addFlag(
      Int64.self,
      name: "tail",
      short: "n",
      brief: "Number of log entries to show.",
      default: 100,
      valueHint: "LINES"
    )
    try logs.addFlag(
      Bool.self,
      name: "follow",
      short: "f",
      brief: "Continue streaming new log entries.",
      default: false
    )
    try logs.addFlag(
      String?.self,
      name: "since",
      brief: "Only return entries newer than a timestamp.",
      valueHint: "RFC3339"
    )

    let run = try root.addSubcommand(
      name: "run",
      brief: "Run a workspace task with forwarded arguments.",
      description: "Use -- to preserve dash-prefixed arguments for the underlying task runner.",
      usageOverride: "\(root.name) run [OPTIONS] <TASK> [-- <ARGS>...]",
      groupId: "operations"
    )
    try run.addPositional(
      Positional(
        name: "task",
        brief: "Task name to execute.",
        required: true,
        allowedValues: ["build", "test", "lint", "package"]
      )
    )
    try run.addPositional(
      Positional(
        name: "args",
        brief: "Arguments forwarded unchanged to the task.",
        variadic: true
      )
    )
    run.setPositionalBounds(min: 1, max: 6)
    try run.addFlag(
      Bool.self,
      name: "offline",
      brief: "Disable network access for the task.",
      default: false
    )

    let config = try root.addSubcommand(
      name: "config",
      brief: "Read and update workspace settings.",
      description:
        "Configuration commands model nested command trees with constrained positional completions.",
      groupId: "operations"
    )
    config.addAlias("cfg")
    config.setHelpOnEmptyArgs(true)

    let configGet = try config.addSubcommand(name: "get", brief: "Read one workspace setting.")
    try configGet.addPositional(settingPositional())

    let configSet = try config.addSubcommand(name: "set", brief: "Update one workspace setting.")
    try configSet.addPositional(settingPositional())
    try configSet.addPositional(
      Positional(name: "value", brief: "New setting value.", required: true))
    configSet.setPositionalBounds(min: 2, max: 2)
  }

  private static func addHiddenCommands(to root: Command) throws {
    let debug = try root.addSubcommand(
      name: "debug",
      brief: "Inspect internal diagnostic state.",
      description: "This command is intentionally hidden from generated public documentation.",
      groupId: "operations",
      isHidden: true
    )
    try debug.addFlag(
      Bool.self,
      name: "dump-tree",
      brief: "Print the registered command tree.",
      isHidden: true
    )
  }

  private static func settingPositional() -> Positional {
    Positional(
      name: "setting",
      brief: "Workspace setting name.",
      required: true,
      allowedValues: ["output", "region", "retries", "telemetry"],
      allowedValuesStyle: .bulletList,
      completion: CompletionMetadata(
        nu: NuCompleter(
          name: "complete-workspace-setting",
          body: "['output', 'region', 'retries', 'telemetry']"
        )
      )
    )
  }
}
