# Pipelines and pipes

A pipeline is a set of transformations that is performed on an HTTP request. These transformations come in the form of a pipe. A pipe is a class which includes `HTTP::Handler` and implements the `#call` method. Handlers can intercept any incoming request and modify the response — useful for request throttling, IP-based whitelisting, or adding custom headers.

Every Amber application defines pipelines with a set of pipes in `config/routes.cr`. Each pipeline applies its transformations to the sets of routes that use it, which gives granular, explicit control over which transformation runs for each request.

## Defining a pipeline

`plug` is the method used to connect a pipe (middleware) to a pipeline. A plug accepts an instance of `HTTP::Handler`:

```crystal
Amber::Server.configure do |app|
  pipeline :web do
    plug Amber::Pipe::Logger.new
    plug Amber::Pipe::Flash.new
    plug Amber::Pipe::Session.new
    plug Amber::Pipe::CSRF.new
  end

  pipeline :static do
    plug HTTP::StaticFileHandler.new("./public")
    plug HTTP::CompressHandler.new
  end
end
```

## Default pipes

Amber provides default pipes for a number of common tasks:

* `Pipe::Static` serves static assets.
* `Pipe::Logger` logs incoming requests.
* `Pipe::CORS` adds support for Cross-Origin Resource Sharing.
* `Pipe::CSRF` adds support against Cross-Site Request Forgery.
* `Pipe::Error` catches RouteNotFound and returns an error response.
* `Pipe::Flash` provides a mechanism to pass flash messages between requests.
* `Pipe::Session` sets up session management.

These can be customized, and new pipes can be created to meet an application's needs.

## Sharing pipelines

If two pipelines share many of the same pipes, the shared pipes can be assigned in one block by naming both pipelines: `pipeline :web, :auth do ... end`. Both `:web` and `:auth` then contain every pipe plugged inside that block, and each can still add its own pipes in a separate block.
