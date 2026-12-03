# Auth API - Java - Katalina Jaramillo
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /src
COPY pom.xml .
RUN mvn -q -B dependency:go-offline
COPY src ./src
RUN mvn -q -B package -DskipTests

FROM eclipse-temurin:17-jre
WORKDIR /app
COPY --from=build /src/target/auth-api.jar /app/auth-api.jar
ENV PORT=8001 \
    DB_ENGINE=sqlite \
    SQLITE_PATH=/data/auth.db
RUN mkdir -p /data
EXPOSE 8001
CMD ["java", "-jar", "/app/auth-api.jar"]
