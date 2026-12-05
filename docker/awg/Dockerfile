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
       util-linux \
    && add-apt-repository -y ppa:amnezia/ppa \
    && curl -fsSL https://3proxy.org/repo/3proxy-release-key.asc -o /usr/share/keyrings/3proxy.asc \
    && printf 'Types: deb\nURIs: https://3proxy.org/repo/deb\nSuites: lts\nComponents: main\nSigned-By: /usr/share/keyrings/3proxy.asc\n' > /etc/apt/sources.list.d/3proxy.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends amneziawg-tools 3proxy \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /etc/amnezia/amneziawg /run/3proxy

COPY entrypoint.sh /usr/local/sbin/awg-netns-entrypoint
RUN chmod 0755 /usr/local/sbin/awg-netns-entrypoint

ENTRYPOINT ["/usr/local/sbin/awg-netns-entrypoint"]
