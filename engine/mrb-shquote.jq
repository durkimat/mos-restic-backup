# quote each argument for /bin/sh and join them: ["node","-e","a'b"] -> 'node' '-e' 'a'\''b'
map("'" + gsub("'"; "'\\''") + "'") | join(" ")
