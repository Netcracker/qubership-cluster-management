# Representative inputs for `task lint:trivy` (trivy config --tf-vars). Same values as tests/codeartifact.tftest.hcl.
environment = "t-s"
repositories = {
  npm-store = { external_connection = "public:npmjs" }
  npm       = { upstreams = ["npm-store"] }
}
