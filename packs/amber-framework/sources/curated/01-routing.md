# Routing

Routing in Amber provides developers a manifest to map application URLs to controller actions. A route connects an HTTP request to a function inside a controller. When an Amber application receives an incoming request for `GET /users/24`, it asks the Amber router to find the corresponding controller action. If the router finds a match, for example `get "users/:id", UsersController, :index`, the request is dispatched to the matching method with the provided parameters — here `UsersController#index` with `{ id: 24 }` in the params hash.

Routes are configured in the `config/routes.cr` file of an Amber project, inside an `Amber::Server.configure` block.

## The routes macro

The `routes` macro accepts a **pipeline** name and an optional **scope**, plus a block where the individual routes are defined. All routes defined within the block use the given pipeline, and their URLs are prefixed with the scope.

```crystal
Amber::Server.configure do |app|
  routes :web, "/v1" do
    get "/about", StaticController, :about
  end
end
```

The route above maps `GET /v1/about` to `StaticController#about`. Each route is defined as `verb resource : String, controller : Symbol, action : Symbol`, for example:

```crystal
routes :static do
  get "/*", StaticController, :index
end
```

A controller action must return a string or render a view; if neither happens, the routes configuration raises an error during compilation.

## Resourceful routes

Besides the HTTP verb macros like `get`, `post` and `put`, the router supports the `resources` macro. `resources` is a quick way to set up resourceful routing for all seven standard actions of a controller in a single line:

```crystal
routes :web do
  resources "/posts", PostsController
end
```

To use resourceful routing, the controller must define and implement all seven standard actions: `index`, `edit`, `new`, `show`, `create`, `destroy`, and `update`. If the controller does not implement all seven actions, an error is raised during compilation. Use the `only` or `except` options to route a subset.

## Inspecting routes

From the root of an Amber project, run:

```text
$ amber routes
```

This prints the standard matrix of HTTP verbs, controllers, actions, pipelines, scopes, and URI patterns that the application defines.
