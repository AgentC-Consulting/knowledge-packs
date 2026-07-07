# Models

The default ORM for Amber is Granite, a lightweight Crystal ORM with adapters for MySQL, PostgreSQL and SQLite. Amber is not tied to a specific model layer, and alternate ORMs such as Jennifer are supported options.

## Granite

Granite is focused on taking the results of a query and mapping them to a model. It does not try to shield the developer from the SQL underneath the mapping. Out of the box, Granite provides common search, read and write methods for models such as `save`, `find_by`, and `destroy`, which map onto standard SQL INSERT, UPDATE and DELETE statements. Granite also supports basic one-to-many relationships with the `belongs_to` and `has_many` macros, which will be familiar to developers experienced with ActiveRecord.

## Jennifer

Jennifer is a full-featured ORM with a dedicated DSL that closely follows the ActiveRecord pattern found in Rails. For applications that want a more full-featured ORM than Granite, Jennifer is a good choice.

Because Amber does not couple to one model layer, integrations with document stores, microservices or legacy systems remain possible: the model layer is a project decision, not a framework mandate.
