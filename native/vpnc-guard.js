// Kuon Connect validation for the pinned upstream Windows routing script.
// No user or gateway data is interpreted by cmd.exe.
function invalidConfig() {
    WScript.Quit(87);
    throw new Error("Invalid VPN routing parameters");
}

function numeric(value) {
    return value !== "" && !/[^0-9]/.test(value);
}

function address(value) {
    return value.length > 0 && value.length <= 80 &&
           !/[^0-9a-fA-F:.]/.test(value) &&
           (value.indexOf(".") >= 0 || value.indexOf(":") >= 0);
}

function cidr(value) {
    var parts = value.split("/");
    return parts.length === 2 && address(parts[0]) &&
           numeric(parts[1]) && Number(parts[1]) <= 128;
}

function env(key) {
    var value = String(rawEnv(key));
    if (key === "LOG2FILE") return "";
    if (!value) return "";
    if (key === "reason" || key === "CISCO_BANNER" || key === "TUNDEV" ||
        key === "LOG_LEVEL") return value;
    if (key === "TUNIDX" || key === "INTERNAL_IP4_MTU" ||
        /^CISCO_(IPV6_)?SPLIT_(INC|EXC)$/.test(key) ||
        /_MASKLEN$/.test(key)) {
        if (!numeric(value) || Number(value) > 4294967295) invalidConfig();
    } else if (key === "INTERNAL_IP4_DNS" || key === "INTERNAL_IP4_NBNS") {
        var values = value.split(" ");
        for (var i = 0; i < values.length; i++)
            if (!address(values[i])) invalidConfig();
    } else if (key === "INTERNAL_IP6_NETMASK") {
        if (!cidr(value)) invalidConfig();
    } else if (!address(value)) invalidConfig();
    return value;
}

function safeCommand(cmd) {
    if (/[^A-Za-z0-9 .:/=_-]/.test(cmd)) invalidConfig();
    var space = cmd.indexOf(" ");
    var name = cmd.substring(0, space);
    if (name !== "route" && name !== "netsh") invalidConfig();
    // cscript.exe is loaded from the trusted installation/system search path.
    var system = WScript.FullName.substring(0, WScript.FullName.lastIndexOf("\\"));
    return '"' + system + '\\' + name + '.exe"' + cmd.substring(space);
}

function validateNetwork() {
    if (env("reason") !== "connect" && env("reason") !== "disconnect") return;
    var names = ["TUNIDX", "VPNGATEWAY", "INTERNAL_IP4_ADDRESS",
        "INTERNAL_IP4_NETMASK", "INTERNAL_IP4_MTU", "INTERNAL_IP4_DNS",
        "INTERNAL_IP4_NBNS", "INTERNAL_IP6_ADDRESS", "INTERNAL_IP6_NETMASK"];
    for (var i = 0; i < names.length; i++) env(names[i]);
    var groups = ["CISCO_SPLIT_INC", "CISCO_SPLIT_EXC", "CISCO_IPV6_SPLIT_INC"];
    for (var g = 0; g < groups.length; g++) {
        var count = Number(env(groups[g]));
        if (count > 4096) invalidConfig();
        for (var j = 0; j < count; j++) {
            var prefix = groups[g] + "_" + j;
            env(prefix + "_ADDR");
            env(prefix + "_MASKLEN");
            if (g < 2) env(prefix + "_MASK");
        }
    }
}
