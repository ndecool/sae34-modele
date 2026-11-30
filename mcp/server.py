import subprocess
from mcp.server import MCPServer

mcp = MCPServer("sae34-noc")

@mcp.tool()
def dns_resolve(name: str) -> str:
    """Résout un nom de domaine avec le résolveur
    BIND de la stack et renvoie les adresses."""
    result = subprocess.run(
        ["dig", "+short", "@dns", name],
        capture_output=True, text=True, timeout=5)
    return result.stdout.strip() or result.stderr.strip()

# TODO : ntp_status, radius_test,
#        radius_list_users, radius_add_user

if __name__ == "__main__":
    mcp.run(transport="streamable-http",
            host="0.0.0.0", port=8000)
