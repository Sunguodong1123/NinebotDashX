/* Crop changed pixels. PNG simplified API, same RGB colour space for both inputs. */
#include <png.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned char *read_image(const char *path, png_image *im) {
    im->version = PNG_IMAGE_VERSION;
    if (!png_image_begin_read_from_file(im,path)) return NULL;
    im->format = PNG_FORMAT_RGB;
    unsigned char *pixels = malloc(PNG_IMAGE_SIZE(*im));
    if (!pixels || !png_image_finish_read(im, NULL, pixels, 0, NULL)) exit(2);
    return pixels;
}
int main(int argc,char **argv) {
    if(argc!=4) return 2;
    png_image base={0}, next={0};
    unsigned char *a=read_image(argv[1],&base), *b=read_image(argv[2],&next);
    if(!a||!b||base.width!=next.width||base.height!=next.height) return 2;
    int w=base.width,h=base.height,l=w,r=-1,t=h,bottom=-1;
    for(int y=0;y<h;y++) for(int x=0;x<w;x++) {
        int i=(y*w+x)*3;
        if(!memcmp(a+i,b+i,3)) continue;
        if(x<l) l=x;
        if(x>r) r=x;
        if(y<t) t=y;
        if(y>bottom) bottom=y;
    }
    if(r<0) return 0;
    png_image out={0};out.version=PNG_IMAGE_VERSION;out.format=PNG_FORMAT_RGBA;
    out.width=r-l+1;out.height=bottom-t+1;
    unsigned char *pixels=calloc(1,PNG_IMAGE_SIZE(out));
    for(int y=t;y<=bottom;y++) for(int x=l;x<=r;x++){
        int i=3*(y*w+x), j=4*((y-t)*out.width+x-l);
        if(memcmp(a+i,b+i,3)){memcpy(pixels+j,b+i,3);pixels[j+3]=255;}
    }
    if(!png_image_write_to_file(&out,argv[3],0,pixels,0,NULL)) return 3;
    printf("%d %d",l,t);
    free(a);free(b);free(pixels);
    return 0;
}
