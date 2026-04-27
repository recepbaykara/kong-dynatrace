local http  = require "resty.http"
local cjson = require "cjson"

local DynatraceHandler = {
  PRIORITY = 800,
  VERSION  = "0.2.0",
}

local function rand_hex(n)
  local t = {}
  for _ = 1, n do
    t[#t+1] = string.format("%02x", math.random(0, 255))
  end
  return table.concat(t)
end

function DynatraceHandler:access(conf)
  math.randomseed(ngx.now() * 1000)
  local trace_id = rand_hex(16)
  local span_id  = rand_hex(8)

  kong.ctx.plugin.trace_id   = trace_id
  kong.ctx.plugin.span_id    = span_id
  kong.ctx.plugin.start_time = ngx.now()

  kong.service.request.set_header(
    "traceparent",
    string.format("00-%s-%s-01", trace_id, span_id)
  )
end

function DynatraceHandler:header_filter(conf)
  kong.ctx.plugin.status = kong.response.get_status()
end

local function send_to_dynatrace(premature, url, token, lines)
  if premature then return end

  local httpc = http.new()
  httpc:set_timeout(3000)

  local ok, err = httpc:request_uri(
    url .. "/api/v2/metrics/ingest",
    {
      method  = "POST",
      body    = lines,
      headers = {
        ["Content-Type"]  = "text/plain; charset=utf-8",
        ["Authorization"] = "Api-Token " .. token,
      },
      ssl_verify        = true,
      keepalive_timeout = 60,
      keepalive_pool    = 10,
    }
  )

  if not ok then
    kong.log.err("[dynatrace] metric gönderilemedi: ", err)
    return
  end

  if ok.status ~= 202 then
    kong.log.warn("[dynatrace] beklenmedik yanıt: HTTP ", ok.status, " — ", ok.body)
  else
    kong.log.notice("[dynatrace] metrikler gönderildi (", ok.status, ")")
  end

  httpc:close()
end

function DynatraceHandler:log(conf)
  if not conf.send_metrics then return end

  local total_ms            = (tonumber(ngx.var.request_time)          or 0) * 1000
  local upstream_ms         = (tonumber(ngx.var.upstream_response_time) or 0) * 1000
  local upstream_connect_ms = (tonumber(ngx.var.upstream_connect_time)  or 0) * 1000
  local upstream_header_ms  = (tonumber(ngx.var.upstream_header_time)   or 0) * 1000
  local kong_latency_ms     = total_ms - upstream_ms

  local req_size  = tonumber(ngx.var.request_length) or 0
  local resp_size = tonumber(ngx.var.bytes_sent)     or 0

  local status = kong.ctx.plugin.status or 0
  local is_2xx = (status >= 200 and status < 300) and 1 or 0
  local is_3xx = (status >= 300 and status < 400) and 1 or 0
  local is_4xx = (status >= 400 and status < 500) and 1 or 0
  local is_5xx = (status >= 500)                  and 1 or 0

  local route    = kong.router.get_route()
  local service  = kong.router.get_service()
  local consumer = kong.client.get_consumer()

  local route_name    = (route    and route.name)    or "unknown"
  local service_name  = (service  and service.name)  or conf.service_name
  local consumer_name = (consumer and consumer.username) or "anonymous"
  local method        = kong.request.get_method() or "unknown"
  local node          = kong.node.get_hostname()  or "unknown"
  local protocol      = ngx.var.scheme            or "unknown"

  local dims = string.format(
    'service="%s",route="%s",status="%d",method="%s",consumer="%s",node="%s",protocol="%s"',
    service_name, route_name, status, method, consumer_name, node, protocol
  )

  local lines = table.concat({
    string.format("kong.request.duration_ms,%s gauge,%f",        dims, total_ms),
    string.format("kong.upstream.latency_ms,%s gauge,%f",        dims, upstream_ms),
    string.format("kong.upstream.connect_ms,%s gauge,%f",        dims, upstream_connect_ms),
    string.format("kong.upstream.header_ms,%s gauge,%f",         dims, upstream_header_ms),
    string.format("kong.kong.latency_ms,%s gauge,%f",            dims, kong_latency_ms),

    string.format("kong.request.count,%s count,delta=1",         dims),
    string.format("kong.request.size_bytes,%s gauge,%d",         dims, req_size),
    string.format("kong.response.size_bytes,%s gauge,%d",        dims, resp_size),

    string.format("kong.request.status_2xx,%s count,delta=%d",   dims, is_2xx),
    string.format("kong.request.status_3xx,%s count,delta=%d",   dims, is_3xx),
    string.format("kong.request.error_4xx,%s count,delta=%d",    dims, is_4xx),
    string.format("kong.request.error_5xx,%s count,delta=%d",    dims, is_5xx),
  }, "\n")

  local ok, err = ngx.timer.at(0, send_to_dynatrace, conf.dt_api_url, conf.dt_api_token, lines)
  if not ok then
    kong.log.err("[dynatrace] timer oluşturulamadı: ", err)
  end
end

return DynatraceHandler
