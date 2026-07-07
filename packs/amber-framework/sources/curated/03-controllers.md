# Controllers

A controller is the middleman between models and views: it makes model data available to the view so it can be displayed, and it saves or updates user data to the model. The controller is the C in MVC. After the router has determined which controller to use for a request, the controller is responsible for making sense of the request and producing the appropriate output. `Amber::Controller::Base` does most of the groundwork and uses conventions to keep this straightforward.

## Naming convention

When defining routes you specify the controller that the route matches to:

```crystal
get "/", ApiController, :index
```

Here `ApiController` is the controller class defined in `./src/controller/api_controller.cr`. Controller class names are `CamelCase`; their file names are `snake_case`.

## Methods and actions

A controller is a Crystal class which inherits from `ApplicationController` and has methods just like any other class. When the application receives a request, the routing determines which controller and action to run; Amber then creates an instance of that controller and runs the method with the same name as the action.

```crystal
class ApiController < ApplicationController
  def index
    client = Client.new
    render("index.slang")
  end
end
```

## Passing data to views

Any local variable declared in the controller method is available in the rendered view:

```crystal
class OrdersController < ApplicationController
  def index
    unfilled_orders = Order.where(fulfilled: false).select
    render("index.html.ecr")
  end
end
```

The view can then iterate `unfilled_orders` directly in its template code.
