# Views

Views are rendered with the Amber `render` macro, which uses the Kilt templating library. Kilt selects the templating engine based on the extension of the file being read — `index.ecr` is rendered with the ECR engine. Kilt itself supports four templating languages (`slang`, `ecr`, `mustache`, and `temel`), of which Amber currently fully supports `slang` and ECR (Embedded Crystal). Amber generators support `slang` and `ecr` templates via the `-t` option when creating a new project.

## Rendering an action's view

`Controller::Base#render` does the heavy lifting of rendering an application's content. To render a different template of the same controller, call render with the template name:

```crystal
def update
  @post = Post.find(params[:id])
  if @post.update(post_params)
    redirect_to(@post)
  else
    render "edit.slang"
  end
end
```

## Rendering a template from another controller

To render a template that belongs to a different controller, pass the template name plus a `path` relative to `src/views`:

```crystal
render "show.slang", path: "views/products"
```

This lets code in one controller (for example an admin controller in `src/controllers/admin`) render a view that lives under another controller's view directory.
