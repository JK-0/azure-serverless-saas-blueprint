# The smallest useful setup: one public app that scales to zero.
project     = "orbit"
alert_email = "ops@example.com"

apps = {
  web = { port = 8000 }
}
