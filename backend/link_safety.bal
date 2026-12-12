// Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.


import ballerina/jballerina.java;
import ballerina/lang.regexp;

// The link check (verify-preview) makes the server visit an address a person gave it. Without a check, it could be made to visit
// addresses only the server can reach (itself, other services, the cloud machine's own settings). Only public addresses are visited.
//
// This lowers the risk of server-side request forgery but does not close it. A name is looked up here, and the HTTP client looks it up again
// when it connects: a host with a short lifetime on its answer (DNS rebinding) can say "public" to this check and "internal" to the request,
// and the answer of verify-preview (a status and a few headers) then tells the caller something about that internal address. The JVM's
// own cache of answers narrows the window but does not remove it. Two things keep the damage small: the client of verify-preview does not
// follow redirects (it must stay that way), and nothing but a status and the framing headers is passed back. The real fix is to block the
// private ranges and the cloud's metadata address for outgoing calls at the network level.

// An address: http or https, a host (a name, a dotted IPv4 number, or an IPv6 number in brackets), an optional port, then a path.
// A user name and password in it ("user:pass@host") are not accepted.
final regexp:RegExp LINK_PARTS = re `^(https?)://([A-Za-z0-9.\-]+|\[[0-9A-Fa-f:.]+\])(:[0-9]{1,5})?([/?#].*)?$`;

// Any control character, a new line included: Java's "$" matches before a final new line, so it is refused before the pattern is tried.
final regexp:RegExp LINK_CONTROL_TEXT = re `[\u{0}-\u{1F}\u{7F}]`;

final regexp:RegExp DOTTED_IPV4 = re `^[0-9]{1,3}(\.[0-9]{1,3}){3}$`;

// A host whose last part is a number is read as a number address by browsers and many tools ("2130706433", "0x7f.1", "0177.0.0.1", "127.1"). A
// name that only uses the letters a to f ("cafe.de") is an ordinary name: its last part is not a number.
final regexp:RegExp LAST_LABEL_IS_NUMBER = re `^([A-Za-z0-9.\-]*\.)?([0-9]+|0[xX][0-9a-fA-F]*)$`;

// Names that are only meant for inside a network.
final readonly & string[] INTERNAL_SUFFIXES = [".localhost", ".local", ".localdomain", ".internal", ".intranet", ".lan", ".home", ".corp", ".private"];

isolated function resolveAddresses(handle host) returns handle|error = @java:Method {
    'class: "java.net.InetAddress",
    name: "getAllByName"
} external;

isolated function addressCount(handle addresses) returns int = @java:Method {
    'class: "java.lang.reflect.Array",
    name: "getLength"
} external;

isolated function addressAt(handle addresses, int index) returns handle = @java:Method {
    'class: "java.lang.reflect.Array",
    name: "get"
} external;

isolated function addressText(handle address) returns handle = @java:Method {
    'class: "java.net.InetAddress",
    name: "getHostAddress"
} external;

# Whether an IPv4 address (as dotted numbers) is one anyone on the internet can be reached at. Loopback, private, link-local (which
# includes the cloud machine's own settings), shared, test, multicast and reserved ranges are not.
#
# + address - The address, as dotted numbers
# + return - True for a public address
isolated function isPublicIpv4(string address) returns boolean {
    string[] parts = regexp:split(re `\.`, address);
    if parts.length() != 4 {
        return false;
    }
    int[] n = [];
    foreach string part in parts {
        int|error value = int:fromString(part);
        if value is error || value < 0 || value > 255 {
            return false;
        }
        n.push(value);
    }
    int a = n[0];
    int b = n[1];
    int c = n[2];
    if a == 0 || a == 10 || a == 127 || a >= 224 {
        return false;
    }
    if (a == 100 && b >= 64 && b <= 127) || (a == 169 && b == 254) || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168) {
        return false;
    }
    if (a == 192 && b == 0 && (c == 0 || c == 2)) || (a == 198 && (b == 18 || b == 19)) || (a == 198 && b == 51 && c == 100) || (a == 203 && b == 0 && c == 113) {
        return false;
    }
    return true;
}

# Whether an IPv6 address (as the machine writes it: lowercase groups of hex, no "::") is a public one.
#
# + address - The address
# + return - True for a public address
isolated function isPublicIpv6(string address) returns boolean {
    string[] groups = regexp:split(re `:`, address.toLowerAscii());
    if groups.length() != 8 {
        return false;
    }
    int[] g = [];
    foreach string group in groups {
        int|error value = int:fromHexString(group == "" ? "0" : group);
        if value is error || value < 0 || value > 65535 {
            return false;
        }
        g.push(value);
    }
    // Loopback, "unspecified" and the addresses made from an IPv4 one (the first six groups are zero).
    if g[0] == 0 && g[1] == 0 && g[2] == 0 && g[3] == 0 && g[4] == 0 && g[5] == 0 {
        return false;
    }
    int first = g[0];
    // Unique-local (fc00::/7), link-local (fe80::/10), site-local (fec0::/10) and multicast (ff00::/8).
    if (first >= 0xfc00 && first <= 0xfdff) || (first >= 0xfe80 && first <= 0xfeff) || first >= 0xff00 {
        return false;
    }
    // Addresses that carry an IPv4 one inside: NAT64 (64:ff9b::/96), 6to4 (2002::/16), Teredo (2001:0::/32), and the documentation range.
    if first == 0x2002 || (first == 0x64 && g[1] == 0xff9b) || (first == 0x2001 && (g[1] == 0 || g[1] == 0xdb8)) {
        return false;
    }
    // The discard-only range (100::/64).
    if first == 0x100 && g[1] == 0 && g[2] == 0 && g[3] == 0 {
        return false;
    }
    // The second documentation range (3fff::/20): the first 16 bits are 3fff and the next 4 bits are zero, so the second group is at most 0fff.
    if first == 0x3fff && g[1] <= 0x0fff {
        return false;
    }
    return true;
}

# Whether an address (as the machine writes it) is a public one.
#
# + address - An IPv4 or IPv6 address
# + return - True for a public address
isolated function isPublicAddress(string address) returns boolean {
    return address.includes(":") ? isPublicIpv6(address) : isPublicIpv4(address);
}

# Whether the server may visit an address: it is a plain http or https address, its host is not a name meant for inside a network, and
# every address the host leads to is a public one. A host that can't be looked up is not visited either.
#
# + url - The address a person gave
# + return - True when it may be visited
isolated function isSafeToVisit(string url) returns boolean {
    if LINK_CONTROL_TEXT.find(url) is regexp:Span {
        return false;
    }
    regexp:Groups? parts = LINK_PARTS.findGroups(url);
    if parts is () || !LINK_PARTS.isFullMatch(url) {
        return false;
    }
    regexp:Span? hostSpan = parts[2];
    if hostSpan is () {
        return false;
    }
    string host = hostSpan.substring().toLowerAscii();
    string bare = host.startsWith("[") ? host.substring(1, host.length() - 1) : host;
    if host.startsWith("[") {
        // The machine reads the address and writes it out in full, so a short form such as "2606:4700::1111" is judged like any other.
        return resolvesOnlyToPublic(bare);
    }
    if DOTTED_IPV4.isFullMatch(bare) {
        return isPublicIpv4(bare);
    }
    // Numbers written in other ways ("2130706433", "0x7f.1") are read as addresses by some tools and not by others: not visited.
    if LAST_LABEL_IS_NUMBER.isFullMatch(bare) || bare == "localhost" || !bare.includes(".") || bare.endsWith(".") {
        return false;
    }
    foreach string suffix in INTERNAL_SUFFIXES {
        if bare.endsWith(suffix) {
            return false;
        }
    }
    return resolvesOnlyToPublic(bare);
}

# Whether every address a host name leads to is a public one.
#
# + host - A host name or an address
# + return - True when it resolves, and only to public addresses
isolated function resolvesOnlyToPublic(string host) returns boolean {
    handle|error addresses = trap resolveAddresses(java:fromString(host));
    if addresses is error {
        return false;
    }
    int count = addressCount(addresses);
    if count == 0 {
        return false;
    }
    foreach int i in 0 ..< count {
        string? text = java:toString(addressText(addressAt(addresses, i)));
        if text is () || !isPublicAddress(text) {
            return false;
        }
    }
    return true;
}
