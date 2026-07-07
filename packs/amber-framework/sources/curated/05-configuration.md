# Configuration

Every Amber project has a `config` directory containing all the configuration files the project uses. The main entry point for an Amber application is `config/application.cr`, which allows overriding settings with dynamic values and using environment variables available to the application process.

## Environments

Each Amber project ships with three default environments: development, test, and production. Each environment is configured in a separate YAML file under `config/environments`. At runtime the framework reads the `AMBER_ENV` environment variable to load the matching configuration — with `AMBER_ENV=staging` the framework expects a `config/environments/staging.yml` file and loads it into the application.

By default the environment is `development`. To run in another environment, set the variable before starting the server process:

```text
$ AMBER_ENV=production amber watch
```

## Reading the current environment

The current Amber environment is returned by the `Amber.env` method. There are also built-in helpers `Amber.env.development?`, `Amber.env.test?`, and `Amber.env.production?` for checking the environment value in code.

## Initializers

Initializers load configuration settings into application components (like mailers) after all frameworks and shards are loaded. To add a new initializer, create a file under `config/initializers` and it is loaded at runtime. A typical initializer configures a third-party shard from `Amber.settings` values and environment variables.
