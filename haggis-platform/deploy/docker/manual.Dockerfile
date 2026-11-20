FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY backend/src/ ./backend/src/
RUN dotnet restore backend/src/Haggis.Infrastructure/Haggis.Infrastructure.csproj
RUN dotnet publish backend/src/Haggis.Infrastructure/Haggis.Infrastructure.csproj -c Release --no-restore -o /publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
COPY --from=build /publish/ ./
ENTRYPOINT ["dotnet", "Haggis.Infrastructure.dll"]
