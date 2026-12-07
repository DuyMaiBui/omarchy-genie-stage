.pragma library

// A Lua string literal for any text, with every byte escaped, so that nothing in
// a path, monitor name or curve name can be read as code.
function quote(value) {
  var bytes = encodeURIComponent(String(value)).replace(/%([0-9A-F]{2})|([^%])/g, function(match, hex, plain) {
    return "\\" + ("00" + (hex ? parseInt(hex, 16) : plain.charCodeAt(0))).slice(-3)
  })
  return "\"" + bytes + "\""
}
