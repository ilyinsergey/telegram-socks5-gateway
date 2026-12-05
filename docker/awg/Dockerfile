FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       ca-certificates \
       curl \
       iproute2 \
       nftables \
       python3 \
       python3-launchpadlib \
       software-properties-common \
    && add-apt-repository -y ppa:amnezia/ppa \
    && apt-get update \
    && apt-get install -y --no-install-recommends amneziawg-tools \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /etc/amnezia/amneziawg

COPY entrypoint.sh /usr/local/sbin/awg-netns-entrypoint
RUN chmod 0755 /usr/local/sbin/awg-netns-entrypoint

ENTRYPOINT ["/usr/local/sbin/awg-netns-entrypoint"]
