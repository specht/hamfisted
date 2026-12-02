FROM neo4j:5.26.33-community

RUN apt-get update && apt-get install -y tzdata && rm -rf /var/lib/apt/lists/*
RUN cp /usr/share/zoneinfo/Europe/Berlin /etc/localtime && echo "Europe/Berlin" > /etc/timezone
