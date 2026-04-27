local typedefs = require "kong.db.schema.typedefs"

return {
  name = "dynatrace",
  fields = {
    { protocols = typedefs.protocols_http },
    { config = {
        type = "record",
        fields = {

          { dt_api_url = {
              type           = "string",
              required       = true,
              referenceable  = true,
          }},

          { dt_api_token = {
              type           = "string",
              required       = true,
              referenceable  = true,
              encrypted      = true,
          }},
          { send_metrics = { type = "boolean", default = true  } },
          { service_name = { type = "string",  default = "kong" } },
        },
    }},
  },
}
