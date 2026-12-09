FROM haskell:9.10.3

RUN mkdir /app
COPY . /app
RUN cd /app && stack build --system-ghc && stack install

EXPOSE 4000

WORKDIR /app
ARG EXECUTABLE

ENTRYPOINT ["stack", "run"]
