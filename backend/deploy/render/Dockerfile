# The server for Render's free plan: 512 MB, a tenth of a processor, and put to
# sleep whenever nobody plays. So what counts here is how soon it is up again,
# and part of that work is done while the image is made. ../../Dockerfile is the
# one for a VPS and stays as it is.
#
# The build context is backend/, see render.yaml.

# ---- build ----
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml .
RUN mvn -B -q dependency:go-offline
COPY src ./src
RUN mvn -B -q clean package -DskipTests
# Laid open, since a jar with jars in it is slower to read and cannot have the
# cache below.
RUN java -Djarmode=tools -jar target/wordbattle-backend-*.jar extract --destination /app --application-filename app.jar

# ---- run ----
# Java 25 and not the 21 the classes are compiled for: the cache came with it.
FROM eclipse-temurin:25-jre-noble
# Render lets the group 1000 read its secret files, and root.
RUN (getent group 1000 || groupadd --gid 1000 secrets) && useradd --system --gid 1000 app
WORKDIR /app
COPY --from=build /app ./
# 330 MB with somebody playing, of the 512 there are. Of the heap some 110 MB are
# in use when nobody does; the rest is what is kept of the classes, the compiled
# code and the threads. The compiler that takes its time (C2) is left out: there
# is no processor for it. The cache below is good for these very options and no
# others, -Xms among them.
ENV JAVA_OPTS="-Xms200m -Xmx200m -Xss512k -XX:+UseSerialGC -XX:MaxMetaspaceSize=160m -XX:ReservedCodeCacheSize=48m -XX:TieredStopAtLevel=1 -XX:+ExitOnOutOfMemoryError"
# The server is started once here, on an empty database in memory, and what Java
# has found out about its classes by then is written to app.aot. It holds no
# compiled code, so it does not matter that this processor is another one. Where
# it does not fit, Java says so and starts without it, only slower. The training has
# more metaspace than the server will: the cache may take 80 % of it, and of 160 MB
# that is not enough for every build of Java.
RUN SPRING_DATASOURCE_URL="jdbc:h2:mem:training;MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE" \
    SPRING_DATASOURCE_USERNAME=sa SPRING_DATASOURCE_PASSWORD= SPRING_DATASOURCE_DRIVER_CLASS_NAME=org.h2.Driver \
    SPRING_FLYWAY_ENABLED=false SPRING_JPA_HIBERNATE_DDL_AUTO=create \
    JWT_SECRET=of-no-use-outside-of-this-one-line-of-the-image \
    java $JAVA_OPTS -XX:MaxMetaspaceSize=256m -XX:AOTCacheOutput=app.aot -Dspring.context.exit=onRefresh -jar app.jar
USER app
# exec, so that a stop is told to the server and not to the shell around it.
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -XX:AOTCache=app.aot -jar app.jar"]
