# Imagem da API de sincronizacao.
#
# Multi-estagio: o SDK (grande, ~800 MB) fica so no estagio de build, e a
# imagem final leva apenas o runtime do ASP.NET mais os binarios publicados.

FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

# O csproj entra sozinho primeiro para que a camada de `restore` fique em cache.
# Sem isso, qualquer mudanca em codigo invalidaria o download dos pacotes.
COPY VoxFinance.Api/VoxFinance.Api.csproj VoxFinance.Api/
RUN dotnet restore VoxFinance.Api/VoxFinance.Api.csproj

COPY VoxFinance.Api/ VoxFinance.Api/
RUN dotnet publish VoxFinance.Api/VoxFinance.Api.csproj \
      -c Release \
      -o /app \
      --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=build /app .

# O Npgsql sonda o GSSAPI (Kerberos) ao iniciar e, sem a biblioteca, cospe
# "Error: libgssapi_krb5.so.2" na primeira linha do log. A conexao usa senha
# e funciona sem ela, mas um "Error:" falso no boot de um app de financas faz
# alguem perder tempo investigando. Sao poucos KB para o log nascer limpo.
RUN apt-get update \
 && apt-get install -y --no-install-recommends libgssapi-krb5-2 \
 && rm -rf /var/lib/apt/lists/*

# Roda como usuario sem privilegio. `APP_UID` ja vem definido nas imagens
# oficiais do .NET; a API nao escreve em disco, so fala com o Postgres.
USER $APP_UID

# Desde o .NET 8 o Kestrel escuta na 8080 dentro de container, nao na 80.
EXPOSE 8080

ENTRYPOINT ["dotnet", "VoxFinance.Api.dll"]
