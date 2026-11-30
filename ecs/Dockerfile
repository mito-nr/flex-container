# New Relic Infrastructure(ECS sidecar)にFlex設定を追加したイメージ
FROM newrelic/nri-ecs:latest
USER root
RUN apk add --no-cache curl jq
COPY flex/post-api.sh /opt/flex/post-api.sh
COPY flex/post-api.yml /etc/newrelic-infra/integrations.d/post-api.yml
RUN chmod +x /opt/flex/post-api.sh
