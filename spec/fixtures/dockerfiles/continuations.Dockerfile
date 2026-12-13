# syntax=docker/dockerfile:1

FROM debian AS builder
RUN echo one \
    # comment
    && echo two
FROM scratch
COPY --from=builder /a /b
