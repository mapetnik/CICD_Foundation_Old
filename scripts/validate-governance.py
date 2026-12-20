"""Validate the privileged governance template without Azure access."""

import argparse
from datetime import datetime, timezone
from pathlib import Path
import re

from environment_config import load_config

ROOT = Path(__file__).resolve().parents[1]
GUID = r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}"
KEY = r"[a-z0-9][a-z0-9-]*"


def require(condition, message):
    if not condition:
        raise ValueError(f"governance: {message}")


def mapping(value, fields=None):
    require(isinstance(value, dict), "expected mapping")
    if fields is not None:
        require(not set(value) - set(fields.split()), f"unknown fields: {sorted(set(value) - set(fields.split()))}")
    return value


def switch(value):
    require(type(value.get("enabled")) is bool, "enabled must be boolean")
    return value["enabled"]


def entries(section, name, fields, limit=64):
    result = mapping(section.get(name, {}))
    for key, entry in result.items():
        require(isinstance(key, str) and len(key) <= limit and re.fullmatch(KEY, key),
                f"{name}: invalid stable key {key!r}")
        switch(mapping(entry, "enabled " + fields))
    return result


def active(collection):
    return {key: value for key, value in collection.items() if value["enabled"]}


def text(value):
    return isinstance(value, str) and bool(value.strip())


def validate(document):
    require(set(document) == {"governance"}, "expected exactly one governance root")
    config = mapping(document["governance"], "enabled management_groups policies")
    enabled = switch(config)
    hierarchy = mapping(config["management_groups"], "enabled id_prefix groups subscription_associations")
    switch(hierarchy)
    prefix = hierarchy.get("id_prefix", "")
    require(isinstance(prefix, str) and (prefix == "" or len(prefix) <= 90 and re.fullmatch(KEY, prefix)), "invalid management group ID prefix")
    groups = entries(hierarchy, "groups", "existing id display_name parent level", 90)
    names = set()
    for key, group in groups.items():
        require(type(group.get("existing")) is bool and text(group.get("display_name")), f"{key}: invalid group declaration")
        level = group.get("level")
        require(type(level) is int and 1 <= level <= 6, f"{key}: invalid hierarchy level")
        name = group.get("id")
        if name is None:
            name = (prefix if level == 1 else f"{prefix}-{key}") if prefix else key
        require(key != "root" and isinstance(name, str) and len(name) <= 90
                and re.fullmatch(KEY, name) and name not in names,
                f"{key}: invalid or duplicate management group ID")
        names.add(name)
        parent = group.get("parent")
        require(parent == "root" if level == 1 else parent in groups and groups[parent]["level"] == level - 1,
                f"{key}: missing parent or cyclic hierarchy")
        if group["enabled"]:
            require(level == 1 or groups[parent]["enabled"], f"{key}: parent is disabled")
    associations = mapping(hierarchy["subscription_associations"], "enabled assignments")
    switch(associations)
    links = entries(associations, "assignments", "management_group subscription_id")
    assigned = set()
    for key, link in active(links).items():
        target = link.get("management_group")
        subscription = link.get("subscription_id")
        require(hierarchy["enabled"] and target in active(groups), f"{key}: management group is disabled")
        require(isinstance(subscription, str) and re.fullmatch(GUID, subscription) and subscription.lower() not in assigned,
                f"{key}: invalid or duplicate subscription")
        assigned.add(subscription.lower())

    policies = mapping(config["policies"], "enabled catalog definitions initiatives targets assignments exemptions remediations")
    switch(policies)
    catalog = entries(policies, "catalog", "definition_id")
    definitions = entries(policies, "definitions", "management_group display_name description mode rule parameters metadata")
    initiatives = entries(policies, "initiatives", "management_group display_name description policies parameters metadata")
    targets = entries(policies, "targets", "id")
    assignments = entries(policies, "assignments", "target policy display_name description enforce managed_identity location parameters", 24)
    exemptions = entries(policies, "exemptions", "assignment target category description expires_on policy_definition_reference_ids")
    remediations = entries(policies, "remediations", "assignment rbac_verified policy_definition_reference_id")
    require(len(set(catalog) | set(definitions) | set(initiatives)) == len(catalog) + len(definitions) + len(initiatives),
            "duplicate policy catalog/definition/initiative key")
    require(not set(groups) & set(targets), "duplicate policy target key")
    require(not any(key.startswith("cicd-state-") for key in (*definitions, *initiatives, *assignments)),
            "State protection names are reserved")
    for key, policy in catalog.items():
        require(isinstance(policy.get("definition_id"), str) and re.fullmatch(
            rf"/providers/Microsoft.Authorization/policy(?:Set)?Definitions/{GUID}", policy["definition_id"], re.I),
            f"{key}: expected public built-in definition or initiative ID")
    for key, item in {**definitions, **initiatives}.items():
        require(item.get("management_group") in groups and text(item.get("display_name")) and text(item.get("description")),
                f"{key}: definition requires a group, display name and description")
        if item["enabled"]:
            require(hierarchy["enabled"] and item["management_group"] in active(groups), f"{key}: definition group is disabled")
    for key, item in definitions.items():
        rule = mapping(item.get("rule"))
        require(set(rule) == {"if", "then"}, f"{key}: expected if/then policy rule")
    for key, item in initiatives.items():
        refs = mapping(item.get("policies"))
        require(bool(refs), f"{key}: initiative must contain policy references")
        for ref, target in refs.items():
            mapping(target, "policy parameters")
            reference = target.get("policy")
            require(reference in catalog or reference in definitions, f"{key}/{ref}: undefined policy reference")
            if reference in catalog:
                require("/policydefinitions/" in catalog[reference]["definition_id"].lower(), f"{key}/{ref}: nested initiative is not supported")
            if item["enabled"]:
                require(reference in active(catalog) or reference in active(definitions), f"{key}/{ref}: policy is disabled")
    for key, target in active(targets).items():
        require(isinstance(target.get("id"), str) and re.fullmatch(
            rf"/subscriptions/{GUID}(/resourceGroups/[A-Za-z0-9_.()-]+)?", target["id"], re.I),
            f"{key}: invalid subscription or resource group target")
    require(len({target["id"].lower() for target in active(targets).values()}) == len(active(targets)),
            "duplicate policy target ID")
    for key, item in assignments.items():
        require(item.get("target") in groups or item.get("target") in targets, f"{key}: unknown assignment target")
        require(item.get("policy") in catalog or item.get("policy") in definitions or item.get("policy") in initiatives,
                f"{key}: unknown policy")
        require(text(item.get("display_name")) and text(item.get("description")), f"{key}: missing assignment description")
        require(type(item.get("enforce")) is bool and type(item.get("managed_identity")) is bool,
                f"{key}: enforce and managed_identity must be boolean")
        if item["managed_identity"]:
            require(text(item.get("location")), f"{key}: managed identity requires location")
        if item["enabled"]:
            require(item["target"] in active(targets) or (hierarchy["enabled"] and item["target"] in active(groups)),
                    f"{key}: target is disabled")
            require(item["policy"] in active(catalog) or item["policy"] in active(definitions) or item["policy"] in active(initiatives),
                    f"{key}: policy is disabled")
    for key, item in active(exemptions).items():
        require(item.get("assignment") in active(assignments) and item.get("category") in {"Waiver", "Mitigated"}
                and text(item.get("description")), f"{key}: exemption requires an enabled assignment and justification")
        assignment = assignments[item["assignment"]]
        target = item.get("target", assignment["target"])
        require(target in active(groups) or target in active(targets), f"{key}: exemption target is disabled or unknown")
        original = assignment["target"]
        if original in targets:
            source_id = targets[original]["id"].lower()
            require(target in targets and (targets[target]["id"].lower() == source_id
                    or targets[target]["id"].lower().startswith(source_id + "/")), f"{key}: exemption target is outside assignment scope")
        elif target in groups:
            ancestors = {target}
            cursor = target
            while groups[cursor]["level"] > 1:
                cursor = groups[cursor]["parent"]
                ancestors.add(cursor)
            require(original in ancestors, f"{key}: exemption group is outside assignment scope")
        # A subscription or RG under a management group requires the live
        # Azure ancestry check, which cannot be proven from offline config.
        try:
            expiry = datetime.fromisoformat(item["expires_on"].replace("Z", "+00:00"))
            require(expiry.utcoffset() is not None and expiry > datetime.now(timezone.utc), f"{key}: exemption must have a future expiration")
        except (AttributeError, KeyError, TypeError, ValueError) as exc:
            raise ValueError(f"governance: {key}: invalid or expired exemption") from exc
    for key, item in active(remediations).items():
        assignment = active(assignments).get(item.get("assignment"), {})
        require(assignment.get("managed_identity") is True and item.get("rbac_verified") is True,
                f"{key}: remediation requires a managed identity and verified RBAC")
    # Off is safe even with populated examples; enabled operations must never be
    # silently ignored by a disabled parent switch.
    if enabled:
        require(hierarchy["enabled"] or not (active(groups) or active(links)), "hierarchy switch is disabled")
        require(associations["enabled"] or not active(links), "association switch is disabled")
        require(policies["enabled"] or not any(active(items) for items in (catalog, definitions, initiatives, targets, assignments, exemptions, remediations)),
                "policy switch is disabled")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("template", nargs="?", type=Path, default=ROOT / "scopes/tenant/governance/governance.yaml")
    args = parser.parse_args()
    try:
        validate(load_config(args.template))
    except (ValueError, KeyError, TypeError, OSError) as exc:
        parser.exit(1, f"{exc}\n")
    print("Governance configuration valid (offline)")
