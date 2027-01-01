#pragma once
#include "lwip/init.h"
#include "lwip/tcp.h"
#include "lwip/timeouts.h"
#include "lwip/etharp.h"
#include "netif/ethernet.h"
#include "rfb.h"

static struct netif adapter;
static struct tcp_pcb *viewer,*listener;
static ip_addr_t allowed;
static const unsigned char mac_address[6]={2,0x4d,0x43,0x53,1,0x50};
static unsigned char batch[1460];
static unsigned batched;
static unsigned last_rx;
static volatile unsigned online;
static volatile unsigned rx_packets,tx_packets;

static err_t setup_netif(struct netif *n) {
    n->name[0]='m';n->name[1]='c';n->mtu=1500;
    n->output=etharp_output;n->linkoutput=wire_output;
    n->flags=NETIF_FLAG_BROADCAST|NETIF_FLAG_ETHARP|NETIF_FLAG_LINK_UP;
    n->hwaddr_len=6;
    memcpy(n->hwaddr,mac_address,6);
    return ERR_OK;
}
static void gone(void *ctx,err_t err) {
    (void)ctx;(void)err;viewer=NULL;batched=0;online=0;
}
static void hangup(void) {
    if(viewer) { tcp_err(viewer,NULL);tcp_abort(viewer);gone(NULL,ERR_ABRT); }
}
static err_t receive_tcp(void *ctx,struct tcp_pcb *pcb,struct pbuf *packet,err_t err) {
    (void)ctx;
    if(!packet) {
        tcp_err(pcb,NULL);tcp_recv(pcb,NULL);
        gone(NULL,ERR_OK);
        if(tcp_close(pcb)!=ERR_OK) { tcp_abort(pcb);return ERR_ABRT; }
        return ERR_OK;
    }
    last_rx=sys_now();
    int ok=err==ERR_OK;
    for(struct pbuf *seg=packet;ok && seg;seg=seg->next)
        ok=rfb_input(seg->payload,seg->len);
    tcp_recved(pcb,packet->tot_len);
    pbuf_free(packet);
    if(!ok) { hangup();return ERR_ABRT; }
    return ERR_OK;
}
static err_t accept_viewer(void *ctx,struct tcp_pcb *pcb,err_t err) {
    (void)ctx;
    if(!pcb) return ERR_VAL;
    if(viewer || err!=ERR_OK || !ip_addr_cmp(&pcb->remote_ip,&allowed)) {
        tcp_abort(pcb);return ERR_ABRT;
    }
    viewer=pcb;batched=0;online=1;last_rx=sys_now();
    tcp_recv(pcb,receive_tcp);tcp_err(pcb,gone);
    ip_set_option(pcb,SOF_KEEPALIVE);
    pcb->keep_idle=15000;pcb->keep_intvl=3000;pcb->keep_cnt=3;
    rfb_start();
    return ERR_OK;
}
static int serve_init(void) {
    ip4_addr_t local,mask,gateway;
    IP4_ADDR(&local,192,168,1,50);
    IP4_ADDR(&mask,255,255,255,0);
    IP4_ADDR(&gateway,0,0,0,0);
    IP4_ADDR(&allowed,192,168,1,100);
    lwip_init();
    if(!netif_add(&adapter,&local,&mask,&gateway,NULL,setup_netif,ethernet_input)) return 0;
    netif_set_default(&adapter);netif_set_up(&adapter);
    struct tcp_pcb *pcb=tcp_new();
    if(!pcb || tcp_bind(pcb,&local,5900)!=ERR_OK) return 0;
    listener=tcp_listen_with_backlog(pcb,1);
    if(!listener) return 0;
    tcp_accept(listener,accept_viewer);
    return 1;
}
static void serve_step(unsigned generation) {
    sys_check_timeouts();
    if(!viewer) return;
    if(rfb.state!=NORMAL && sys_now()-last_rx>10000) {hangup();return;}
    // Coalesce small Hextile records. Keep the batch for retransmission
    // to the lwIP send queue if its pbuf pool is temporarily exhausted.
    for(int k=0;k<4 && viewer;k++) {
        if(!batched) {
            while(batched<sizeof batch) {
                rfb_generate(sys_now(),generation);
                unsigned n=rfb.used-rfb.off;
                if(!n) break;
                if(n>sizeof batch-batched) n=sizeof batch-batched;
                memcpy(batch+batched,rfb.out+rfb.off,n);
                rfb.off+=n;batched+=n;
            }
        }
        if(!batched || tcp_sndbuf(viewer)<batched) break;
        err_t result=tcp_write(viewer,batch,batched,TCP_WRITE_FLAG_COPY);
        if(result==ERR_MEM) break;
        if(result!=ERR_OK) { hangup();return; }
        batched=0;
    }
    if(viewer) tcp_output(viewer);
}
