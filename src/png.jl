# PNG checksums use the IEEE polynomial. Only the 13 bytes of the new pHYs
# chunk (type and payload) need a checksum; image chunks pass through intact.
function _png_crc32(bytes)
    crc = typemax(UInt32)
    for byte in bytes
        crc = xor(crc, byte)
        for _ in 1:8
            crc = isodd(crc) ? xor(crc >> 1, 0xedb88320) : crc >> 1
        end
    end
    return ~crc
end

function _write_png_with_dpi(source::AbstractString, destination::AbstractString, dpi::Real)
    pixels_per_metre = round(dpi / 0.0254)
    1 <= pixels_per_metre <= typemax(UInt32) ||
        throw(ArgumentError("PNG cannot store the requested resolution of $dpi DPI"))
    density = hton(UInt32(pixels_per_metre))
    buf = IOBuffer()
    write(buf, "pHYs", density, density, UInt8(1))  # unit 1 denotes metres
    chunk = take!(buf)

    open(source) do src
        signature = read(src, 8)
        signature == b"\x89PNG\r\n\x1a\n" || error("SVG converter produced an invalid PNG")
        open(destination, "w") do dest
            write(dest, signature)
            while true
                length_field = read(src, UInt32)
                kind = String(read(src, 4))
                remaining = Int(ntoh(length_field)) + 4  # payload and checksum
                if kind == "IDAT"
                    # pHYs must precede the first image-data chunk.
                    write(dest, hton(UInt32(9)), chunk, hton(_png_crc32(chunk)))
                    write(dest, length_field, kind)
                    write(dest, src)
                    break
                elseif kind == "pHYs"
                    skip(src, remaining)
                else
                    write(dest, length_field, kind, read(src, remaining))
                end
            end
        end
    end
    return destination
end
