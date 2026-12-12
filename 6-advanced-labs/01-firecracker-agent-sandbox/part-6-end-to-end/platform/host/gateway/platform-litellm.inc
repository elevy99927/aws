# The one upstream for inference: LiteLLM on the host's loopback. Answers may stream.
proxy_pass http://127.0.0.1:4000;
proxy_set_header Host 127.0.0.1;
proxy_http_version 1.1;
proxy_set_header Connection "";
proxy_buffering off;
proxy_read_timeout 300s;
