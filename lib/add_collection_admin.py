import os
import re
import sys
import uuid

from globus_sdk import GCSRoleDocument
from globus_sdk.scopes import AuthScopes

from globus_cli.login_manager import LoginManager
from globus_cli.login_manager.errors import MissingLoginError


EMAIL_RE = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")
ROLES = {"administrator", "access_manager", "activity_manager", "activity_monitor"}


def add_collection_admin(manager, endpoint_id, collection_id, email, role):
    if role not in ROLES:
        raise ValueError(f"Invalid collection role: {role}")
    if not EMAIL_RE.fullmatch(email):
        raise ValueError(f"Invalid email address: {email}")

    gcs_client = manager.get_gcs_client(endpoint_id=endpoint_id)
    gcs_client.get_collection(collection_id)
    manager.add_requirement(AuthScopes.resource_server, [AuthScopes.view_identities])
    manager.assert_logins(AuthScopes.resource_server)

    auth_client = manager.get_auth_client()
    identities = auth_client.get_identities(usernames=email, provision=True)["identities"]
    if len(identities) != 1 or not identities[0].get("id"):
        raise RuntimeError(f"Globus Auth did not return an identity for {email}")
    identity_id = uuid.UUID(identities[0]["id"])

    result = gcs_client.create_role(GCSRoleDocument(
        collection=str(collection_id),
        principal=f"urn:globus:auth:identity:{identity_id}",
        role=role,
    ))
    return identity_id, result


def main():
    if len(sys.argv) != 5:
        raise SystemExit("Usage: add_collection_admin.py <endpoint ID> <collection ID> <email> <role>")
    endpoint_id, collection_id, email, role = sys.argv[1:]
    endpoint_id = uuid.UUID(endpoint_id)
    collection_id = uuid.UUID(collection_id)

    manager = LoginManager()
    try:
        try:
            identity_id, result = add_collection_admin(manager, endpoint_id, collection_id, email, role)
        except MissingLoginError as error:
            if AuthScopes.resource_server not in error.missing_servers:
                raise
            globus = os.environ.get("GLOBUS", "globus")
            raise SystemExit(
                "Globus Auth login or identity-lookup consent is missing. "
                f"Run '{globus} login' if needed, then run:\n\n"
                f"  {globus} session update --scope "
                f"{AuthScopes.view_identities} YOUR_GLOBUS_USERNAME\n\n"
                "Replace YOUR_GLOBUS_USERNAME with your own Globus username."
            ) from error
        print(f"Granted {role} role to {email} (identity {identity_id})")
        if result.get("id"):
            print(f"Role ID: {result['id']}")
    finally:
        manager.close()


if __name__ == "__main__":
    main()