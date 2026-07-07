# The Amber CLI

Amber has a built-in CLI tool to make development easier. The available subcommands, each with a short alias, are:

* `db`, `database` — performs database maintenance tasks
* `e`, `encrypt` — encrypts the environment YAML file
* `x`, `exec` — executes Crystal code within the application scope
* `g`, `generate` — generates Amber classes
* `n`, `new` — generates a new Amber project
* `routes` — prints all defined application routes
* `w`, `watch` — starts the Amber development server and rebuilds on file changes

Every command documents itself with `-h` or `--help`.

## Creating a new application

The `amber new` command creates a new Amber application with a default directory structure and configuration at the path you specify:

```text
$ amber new myapp -d pg -t slang -m granite
```

Its options preconfigure the project:

* `-d, --database` — database: `pg`, `mysql` or `sqlite` (default: `pg`)
* `-t, --template` — template engine: `slang` or `ecr` (default: `slang`)
* `-m, --model` — model layer: `granite` (default: `granite`)

Extra command-line arguments to be used every time `amber new` runs can be stored in the `.amber.yml` configuration file in the project root.

## Generators

Generators get an application up and running quickly and keep code consistent and following convention. Run `amber generate` with a TYPE, NAME and optional FIELDS:

```text
$ amber generate scaffold Post title:string body:text published:bool
```

The available generator types are: `scaffold`, `model`, `controller`, `migration`, `mailer`, `socket`, `channel`, and `auth`. Scaffolding creates the model (and specs), views, controller (and specs) and migrations for a resource. Generators accept multi-word names in either `CamelCase` or `snake_case`; class names become `CamelCase` and file names `snake_case`.
