FROM scratch
COPY <<'EOF' /hello
FROM not-an-instruction
EOF
RUN <<-ONE <<TWO
	foo
	ONE
bar
TWO
